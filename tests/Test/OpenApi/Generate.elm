module Test.OpenApi.Generate exposing (fuzzInputName, fuzzTitle, issue48, noEnumSort, nullableRef, pathLevelParams, pr267, uuidArrayParam)

import Ansi.Color
import CliMonad
import Dict
import Dict.Extra
import Diff
import Diff.ToString
import Elm
import Expect
import FastDict
import FastSet
import Fuzz
import Json.Decode
import Json.Encode
import OpenApi
import OpenApi.Config
import OpenApi.Generate
import String.Extra
import String.Multiline
import Test exposing (Test)
import Utils
import Yaml.Decode


moduleNames : List { a | moduleName : List String } -> String
moduleNames modules =
    modules
        |> List.map (\{ moduleName } -> String.join "." moduleName)
        |> String.Extra.toSentenceOxford


expectModuleName : { a | moduleName : List String } -> List String -> Expect.Expectation
expectModuleName file expectedPath =
    Expect.equal file.moduleName expectedPath
        |> Expect.onFail
            ("Expected to generate a file with the module name "
                ++ String.join "." expectedPath
                ++ " but I found "
                ++ moduleNames [ file ]
            )


composeExpectations : List Expect.Expectation -> Expect.Expectation
composeExpectations expectations =
    Expect.all
        (List.map (\x -> always x) expectations)
        ()


fuzzInputName : Test
fuzzInputName =
    Test.fuzz Fuzz.string
        "sanitizeModuleName"
    <|
        \inputName ->
            let
                moduleName : Maybe String
                moduleName =
                    Utils.sanitizeModuleName inputName
            in
            if String.any Char.isAlphaNum inputName then
                case moduleName of
                    Just finalName ->
                        if String.all Char.isAlphaNum finalName then
                            Expect.pass

                        else
                            Expect.fail ("Unexpected chars in module name: " ++ finalName)

                    Nothing ->
                        Expect.fail "Unexpected Nothing"

            else
                Expect.equal moduleName Nothing


fuzzTitle : Test
fuzzTitle =
    Test.fuzz Fuzz.string
        "valid output file & module name"
    <|
        \inputName ->
            let
                oasString : String
                oasString =
                    """{
  "openapi": "3.1.0",
  "info": {
    "title":    \"""" ++ inputName ++ """",
    "version": "1.0.0"
  },
  "paths": {
    "/": {
      "get": {
      }
    }
  }
}"""
            in
            case Json.Decode.decodeString OpenApi.decode oasString of
                Err _ ->
                    Expect.pass

                Ok oas ->
                    let
                        namespace : List String
                        namespace =
                            Utils.sanitizeModuleName inputName
                                |> Maybe.withDefault "Carl"
                                |> List.singleton

                        genFiles :
                            Result
                                CliMonad.Message
                                { modules :
                                    List
                                        { moduleName : List String
                                        , declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration }
                                        }
                                , warnings : List CliMonad.Message
                                , requiredPackages : FastSet.Set String
                                }
                        genFiles =
                            OpenApi.Generate.files
                                { namespace = namespace
                                , generateTodos = False
                                , effectTypes = [ OpenApi.Config.ElmHttpCmd, OpenApi.Config.ElmHttpTask ]
                                , server = OpenApi.Config.Default
                                , formats = OpenApi.Config.defaultFormats
                                , warnOnMissingEnums = True
                                , keepGoing = False
                                , noEnumSort = False
                                , decodeComplete = False
                                }
                                oas
                    in
                    case genFiles of
                        Err e ->
                            Expect.fail ("Error in generation: " ++ Debug.toString e)

                        Ok { modules } ->
                            case modules of
                                [ jsonFile, apiFile, helperFile ] ->
                                    let
                                        jsonPath : List String
                                        jsonPath =
                                            namespace ++ [ "Json" ]

                                        apiPath : List String
                                        apiPath =
                                            namespace ++ [ "Api" ]

                                        helperPath : List String
                                        helperPath =
                                            namespace ++ [ "OpenApi" ]
                                    in
                                    composeExpectations
                                        [ expectModuleName jsonFile jsonPath
                                        , expectModuleName apiFile apiPath
                                        , expectModuleName helperFile helperPath
                                        ]

                                [] ->
                                    Expect.fail "Expected to generate 3 files but found none"

                                _ ->
                                    Expect.fail
                                        ("Expected to generate 3 files but found "
                                            ++ (List.length modules |> String.fromInt)
                                            ++ ": "
                                            ++ moduleNames modules
                                        )


{-| Known bug: <https://github.com/wolfadex/elm-open-api-cli/issues/48>
-}
issue48 : Test
issue48 =
    Test.test "The OAS title: service API (params in:body)" <|
        \() ->
            let
                moduleName : Maybe String
                moduleName =
                    Utils.sanitizeModuleName "service API (params in:body)"
            in
            Expect.equal moduleName (Just "ServiceApiParamsInBody")


pr267 : Test
pr267 =
    Test.test "Responses and schemas don't clash" <|
        \() ->
            let
                oasString : String
                oasString =
                    String.Multiline.here """
                        openapi: 3.0.1
                        info:
                          title: "Simple Ref"
                          version: 1.0.0
                        components:
                          schemas:
                            Forbidden:
                              $ref: "#/components/schemas/Message"
                            Message:
                              type: object
                              properties:
                                msg:
                                  type: string
                              required:
                                - msg
                          responses:
                            Forbidden:
                              description: Wrong credentials
                              content:
                                application/json:
                                  schema:
                                    $ref: "#/components/schemas/Forbidden"
                        paths:
                          "/api":
                            get:
                              responses:
                                200:
                                  $ref: "#/components/responses/Forbidden"
                    """
            in
            case
                oasString
                    |> Yaml.Decode.fromString yamlToJsonValueDecoder
                    |> Result.mapError Debug.toString
                    |> Result.andThen
                        (\json ->
                            json
                                |> Json.Decode.decodeValue OpenApi.decode
                                |> Result.mapError Debug.toString
                        )
            of
                Err e ->
                    Expect.fail e

                Ok oas ->
                    let
                        genFiles :
                            Result
                                CliMonad.Message
                                { modules :
                                    List
                                        { moduleName : List String
                                        , declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration }
                                        }
                                , warnings : List CliMonad.Message
                                , requiredPackages : FastSet.Set String
                                }
                        genFiles =
                            OpenApi.Generate.files
                                { namespace = [ "Output" ]
                                , generateTodos = False
                                , effectTypes = [ OpenApi.Config.ElmHttpCmd, OpenApi.Config.ElmHttpTask ]
                                , server = OpenApi.Config.Default
                                , formats = OpenApi.Config.defaultFormats
                                , warnOnMissingEnums = True
                                , keepGoing = False
                                , noEnumSort = False
                                , decodeComplete = False
                                }
                                oas
                    in
                    case genFiles of
                        Err e ->
                            Expect.fail ("Error in generation: " ++ Debug.toString e)

                        Ok { modules } ->
                            case modules of
                                [ apiFile, jsonFile, jsonResponsesFile, typesFile, typesResponsesFile ] ->
                                    let
                                        jsonFileString : String
                                        jsonFileString =
                                            String.Multiline.here """
                                                module Output.Json exposing
                                                    ( decodeForbidden, decodeMessage
                                                    , encodeForbidden, encodeMessage
                                                    )
                        
                                                {-|
                                                @docs decodeForbidden, decodeMessage
                        
                                                @docs encodeForbidden, encodeMessage
                                                -}
                        
                        
                                                import Json.Decode
                                                import Json.Encode
                                                import OpenApi.Common
                                                import Output.Types
                        
                        
                                                {- ## Decoders -}
                        
                        
                                                decodeForbidden : Json.Decode.Decoder Output.Types.Forbidden
                                                decodeForbidden =
                                                    decodeMessage
                        
                        
                                                decodeMessage : Json.Decode.Decoder Output.Types.Message
                                                decodeMessage =
                                                    Json.Decode.succeed (\\msg -> { msg = msg })
                                                        |> OpenApi.Common.jsonDecodeAndMap
                                                               (Json.Decode.field "msg" Json.Decode.string)
                        
                        
                                                {- ## Encoders -}
                        
                        
                                                encodeForbidden : Output.Types.Forbidden -> Json.Encode.Value
                                                encodeForbidden =
                                                    encodeMessage
                        
                        
                                                encodeMessage : Output.Types.Message -> Json.Encode.Value
                                                encodeMessage rec =
                                                    Json.Encode.object [ ( "msg", Json.Encode.string rec.msg ) ]
                                            """

                                        jsonResponsesFileString : String
                                        jsonResponsesFileString =
                                            String.Multiline.here """
                                                module Output.Json.Responses exposing
                                                    ( decodeForbidden
                                                    , encodeForbidden
                                                    )
                        
                                                {-|
                                                @docs decodeForbidden
                        
                                                @docs encodeForbidden
                                                -}
                        
                        
                                                import Json.Decode
                                                import Json.Encode
                                                import Output.Json
                                                import Output.Types
                                                import Output.Types.Responses
                        
                        
                                                {- ## Decoders -}
                        
                        
                                                decodeForbidden : Json.Decode.Decoder Output.Types.Responses.Forbidden
                                                decodeForbidden =
                                                    Output.Json.decodeForbidden
                        
                        
                                                {- ## Encoders -}
                        
                        
                                                encodeForbidden : Output.Types.Responses.Forbidden -> Json.Encode.Value
                                                encodeForbidden =
                                                    Output.Json.encodeForbidden
                                            """

                                        apiFileString : String
                                        apiFileString =
                                            String.Multiline.here """
                                                module Output.Api exposing ( api, apiTask )
                        
                                                {-|
                                                @docs api, apiTask
                                                -}
                        
                        
                                                import Dict
                                                import Http
                                                import Json.Decode
                                                import OpenApi.Common
                                                import Output.Json.Responses
                                                import Output.Types.Responses
                                                import Task
                                                import Url.Builder
                        
                        
                                                {- ## Operations -}
                        
                        
                                                api config =
                                                    Http.request
                                                        { url = Url.Builder.absolute [ "api" ] []
                                                        , method = "GET"
                                                        , headers = []
                                                        , expect =
                                                            OpenApi.Common.expectJsonCustom
                                                                (Dict.fromList [])
                                                                Output.Json.Responses.decodeForbidden
                                                                config.toMsg
                                                        , body = Http.emptyBody
                                                        , timeout = Nothing
                                                        , tracker = Nothing
                                                        }
                        
                        
                                                apiTask :
                                                    {}
                                                    -> Task.Task (OpenApi.Common.Error err String) Output.Types.Responses.Forbidden
                                                apiTask config =
                                                    Http.task
                                                        { url = Url.Builder.absolute [ "api" ] []
                                                        , method = "GET"
                                                        , headers = []
                                                        , resolver =
                                                            OpenApi.Common.jsonResolverCustom
                                                                (Dict.fromList [])
                                                                Output.Json.Responses.decodeForbidden
                                                        , body = Http.emptyBody
                                                        , timeout = Nothing
                                                        }
                                            """

                                        typesFileString : String
                                        typesFileString =
                                            String.Multiline.here """
                                                module Output.Types exposing ( Forbidden, Message )
                        
                                                {-|
                                                @docs Forbidden, Message
                                                -}
                        
                        
                        
                                                {- ## Aliases -}
                        
                        
                                                type alias Forbidden =
                                                    Message
                        
                        
                                                type alias Message =
                                                    { msg : String }
                                            """

                                        typesResponsesFileString : String
                                        typesResponsesFileString =
                                            String.Multiline.here """
                                                module Output.Types.Responses exposing ( Forbidden )
                                                
                                                {-|
                                                @docs Forbidden
                                                -}
                                                
                                                
                                                import Output.Types
                                                
                                                
                                                {- ## Aliases -}
                                                
                                                
                                                type alias Forbidden =
                                                    Output.Types.Forbidden
                                            """
                                    in
                                    composeExpectations
                                        [ expectEqualMultiline apiFileString (fileToString apiFile)
                                        , expectEqualMultiline jsonFileString (fileToString jsonFile)
                                        , expectEqualMultiline jsonResponsesFileString (fileToString jsonResponsesFile)
                                        , expectEqualMultiline typesFileString (fileToString typesFile)
                                        , expectEqualMultiline typesResponsesFileString (fileToString typesResponsesFile)
                                        ]

                                [] ->
                                    Expect.fail "Expected to generate 3 files but found none"

                                _ ->
                                    Expect.fail
                                        ("Expected to generate 3 files but found "
                                            ++ (List.length modules |> String.fromInt)
                                            ++ ": "
                                            ++ moduleNames modules
                                        )


uuidArrayParam : Test
uuidArrayParam =
    Test.test "UUID array query params use Uuid.toString" <|
        \() ->
            let
                oasString : String
                oasString =
                    String.Multiline.here """
                        openapi: "3.1.0"
                        info:
                          title: "UUID Array Test"
                          version: "1.0.0"
                        paths:
                          /items:
                            get:
                              operationId: getItems
                              parameters:
                                - in: query
                                  name: ids
                                  required: false
                                  schema:
                                    type: array
                                    items:
                                      type: string
                                      format: uuid
                              responses:
                                "200":
                                  description: OK
                                  content:
                                    application/json:
                                      schema:
                                        type: object
                                        properties:
                                          count:
                                            type: integer
                                        required:
                                          - count
                    """
            in
            case
                oasString
                    |> Yaml.Decode.fromString yamlToJsonValueDecoder
                    |> Result.mapError Debug.toString
                    |> Result.andThen
                        (\json ->
                            json
                                |> Json.Decode.decodeValue OpenApi.decode
                                |> Result.mapError Debug.toString
                        )
            of
                Err e ->
                    Expect.fail e

                Ok oas ->
                    let
                        genFiles :
                            Result
                                CliMonad.Message
                                { modules :
                                    List
                                        { moduleName : List String
                                        , declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration }
                                        }
                                , warnings : List CliMonad.Message
                                , requiredPackages : FastSet.Set String
                                }
                        genFiles =
                            OpenApi.Generate.files
                                { namespace = [ "Output" ]
                                , generateTodos = False
                                , effectTypes = [ OpenApi.Config.ElmHttpCmd ]
                                , server = OpenApi.Config.Default
                                , formats = OpenApi.Config.defaultFormats
                                , warnOnMissingEnums = True
                                , keepGoing = False
                                , noEnumSort = False
                                , decodeComplete = False
                                }
                                oas
                    in
                    case genFiles of
                        Err e ->
                            Expect.fail ("Error in generation: " ++ Debug.toString e)

                        Ok { modules } ->
                            case modules of
                                [ _, apiFile ] ->
                                    let
                                        apiFileContents : String
                                        apiFileContents =
                                            fileToString apiFile
                                    in
                                    Expect.all
                                        [ \_ -> expectContains "import Uuid" apiFileContents
                                        , \_ -> expectContains "List Uuid.Uuid" apiFileContents
                                        , \_ -> expectContains "OpenApi.Common.toParamStringStringUuid" apiFileContents
                                        ]
                                        ()

                                [] ->
                                    Expect.fail "Expected to generate 2 files but found none"

                                _ ->
                                    Expect.fail
                                        ("Expected to generate 2 files but found "
                                            ++ (List.length modules |> String.fromInt)
                                            ++ ": "
                                            ++ moduleNames modules
                                        )


noEnumSort : Test
noEnumSort =
    Test.test "Enum variants preserve spec order when noEnumSort is True, and named enums still resolve in query params" <|
        \() ->
            let
                oasString : String
                oasString =
                    String.Multiline.here """
                        openapi: "3.1.0"
                        info:
                          title: "Enum Order Test"
                          version: "1.0.0"
                        components:
                          schemas:
                            Fruit:
                              type: string
                              enum:
                                - cherry
                                - apple
                                - banana
                        paths:
                          /items:
                            get:
                              operationId: getItems
                              parameters:
                                - in: query
                                  name: fruit
                                  required: false
                                  schema:
                                    $ref: "#/components/schemas/Fruit"
                                - in: query
                                  name: fruits
                                  required: false
                                  schema:
                                    type: array
                                    items:
                                      $ref: "#/components/schemas/Fruit"
                              responses:
                                "200":
                                  description: OK
                                  content:
                                    application/json:
                                      schema:
                                        type: object
                                        properties:
                                          count:
                                            type: integer
                                        required:
                                          - count
                    """
            in
            case
                oasString
                    |> Yaml.Decode.fromString yamlToJsonValueDecoder
                    |> Result.mapError Debug.toString
                    |> Result.andThen
                        (\json ->
                            json
                                |> Json.Decode.decodeValue OpenApi.decode
                                |> Result.mapError Debug.toString
                        )
            of
                Err e ->
                    Expect.fail e

                Ok oas ->
                    let
                        generate :
                            Bool
                            ->
                                Result
                                    CliMonad.Message
                                    { modules :
                                        List
                                            { moduleName : List String
                                            , declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration }
                                            }
                                    , warnings : List CliMonad.Message
                                    , requiredPackages : FastSet.Set String
                                    }
                        generate noEnumSort_ =
                            OpenApi.Generate.files
                                { namespace = [ "Output" ]
                                , generateTodos = False
                                , effectTypes = [ OpenApi.Config.ElmHttpCmd ]
                                , server = OpenApi.Config.Default
                                , formats = OpenApi.Config.defaultFormats
                                , warnOnMissingEnums = True
                                , keepGoing = False
                                , noEnumSort = noEnumSort_
                                , decodeComplete = False
                                }
                                oas

                        moduleAsString :
                            List String
                            -> List { moduleName : List String, declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration } }
                            -> String
                        moduleAsString name modules =
                            modules
                                |> List.filter (\m -> m.moduleName == name)
                                |> List.head
                                |> Maybe.map fileToString
                                |> Maybe.withDefault ""
                    in
                    case ( generate True, generate False ) of
                        ( Ok unsorted, Ok sorted ) ->
                            Expect.all
                                [ \_ ->
                                    -- Unsorted: spec order cherry, apple, banana
                                    moduleAsString [ "Output", "Types" ] unsorted.modules
                                        |> expectContains "= Fruit__Cherry\n    | Fruit__Apple\n    | Fruit__Banana"
                                , \_ ->
                                    -- Sorted: alphabetical apple, banana, cherry
                                    moduleAsString [ "Output", "Types" ] sorted.modules
                                        |> expectContains "= Fruit__Apple\n    | Fruit__Banana\n    | Fruit__Cherry"
                                , \_ ->
                                    -- Named enum resolves in query params even when --no-enum-sort is set
                                    moduleAsString [ "Output", "Api" ] unsorted.modules
                                        |> expectOccurrenceCount 2 "Output.Types.fruitToString"
                                , \_ ->
                                    -- And still resolves on the sorted path
                                    moduleAsString [ "Output", "Api" ] sorted.modules
                                        |> expectOccurrenceCount 2 "Output.Types.fruitToString"
                                ]
                                ()

                        ( Err e, _ ) ->
                            Expect.fail ("Error generating unsorted: " ++ Debug.toString e)

                        ( _, Err e ) ->
                            Expect.fail ("Error generating sorted: " ++ Debug.toString e)


pathLevelParams : Test
pathLevelParams =
    Test.test "Path-level parameters are merged into operations" <|
        \() ->
            let
                oasString : String
                oasString =
                    String.Multiline.here """
                        openapi: "3.1.0"
                        info:
                          title: "Path Level Params Test"
                          version: "1.0.0"
                        paths:
                          /orgs/{orgId}/teams/{teamId}/items:
                            parameters:
                              - $ref: '#/components/parameters/orgIdParam'
                              - in: path
                                name: teamId
                                required: true
                                schema:
                                  type: string
                            get:
                              operationId: getItems
                              parameters:
                                - in: query
                                  name: status
                                  required: false
                                  schema:
                                    type: string
                              responses:
                                "200":
                                  description: OK
                                  content:
                                    application/json:
                                      schema:
                                        type: object
                                        properties:
                                          count:
                                            type: integer
                                        required:
                                          - count
                        components:
                          parameters:
                            orgIdParam:
                              in: path
                              name: orgId
                              required: true
                              schema:
                                type: string
                    """
            in
            case
                oasString
                    |> Yaml.Decode.fromString yamlToJsonValueDecoder
                    |> Result.mapError Debug.toString
                    |> Result.andThen
                        (\json ->
                            json
                                |> Json.Decode.decodeValue OpenApi.decode
                                |> Result.mapError Debug.toString
                        )
            of
                Err e ->
                    Expect.fail e

                Ok oas ->
                    let
                        genFiles :
                            Result
                                CliMonad.Message
                                { modules :
                                    List
                                        { moduleName : List String
                                        , declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration }
                                        }
                                , warnings : List CliMonad.Message
                                , requiredPackages : FastSet.Set String
                                }
                        genFiles =
                            OpenApi.Generate.files
                                { namespace = [ "Output" ]
                                , generateTodos = False
                                , effectTypes = [ OpenApi.Config.ElmHttpCmd ]
                                , server = OpenApi.Config.Default
                                , formats = OpenApi.Config.defaultFormats
                                , warnOnMissingEnums = True
                                , keepGoing = False
                                , noEnumSort = False
                                , decodeComplete = False
                                }
                                oas
                    in
                    case genFiles of
                        Err e ->
                            Expect.fail ("Error in generation: " ++ Debug.toString e)

                        Ok { modules } ->
                            case modules of
                                [ apiFile ] ->
                                    let
                                        apiFileString : String
                                        apiFileString =
                                            String.Multiline.here """
                                                module Output.Api exposing ( getItems )

                                                {-|
                                                @docs getItems
                                                -}


                                                import Dict
                                                import Http
                                                import Json.Decode
                                                import OpenApi.Common
                                                import Url.Builder


                                                {- ## Operations -}


                                                getItems :
                                                    { toMsg : Result (OpenApi.Common.Error e String) { count : Int } -> msg
                                                    , params : { orgId : String, teamId : String, status : Maybe String }
                                                    }
                                                    -> Cmd msg
                                                getItems config =
                                                    Http.request
                                                        { url =
                                                            Url.Builder.absolute
                                                                [ "orgs"
                                                                , config.params.orgId
                                                                , "teams"
                                                                , config.params.teamId
                                                                , "items"
                                                                ]
                                                                (List.filterMap
                                                                     Basics.identity
                                                                     [ Maybe.map
                                                                         (Url.Builder.string "status")
                                                                         config.params.status
                                                                     ]
                                                                )
                                                        , method = "GET"
                                                        , headers = []
                                                        , expect =
                                                            OpenApi.Common.expectJsonCustom
                                                                (Dict.fromList [])
                                                                (Json.Decode.succeed (\\count -> { count = count })
                                                                     |> OpenApi.Common.jsonDecodeAndMap
                                                                            (Json.Decode.field "count" Json.Decode.int)
                                                                )
                                                                config.toMsg
                                                        , body = Http.emptyBody
                                                        , timeout = Nothing
                                                        , tracker = Nothing
                                                        }
                                            """
                                    in
                                    expectEqualMultiline apiFileString (fileToString apiFile)

                                _ ->
                                    Expect.fail
                                        ("Expected to generate 1 file but found "
                                            ++ (List.length modules |> String.fromInt)
                                            ++ ": "
                                            ++ moduleNames modules
                                        )


{-| Regression test for <https://github.com/wolfadex/elm-open-api-cli/issues/321>
-}
nullableRef : Test
nullableRef =
    Test.test "Nullable references stay nullable" <|
        \() ->
            let
                oasString : String
                oasString =
                    String.Multiline.here """
                        openapi: 3.0.3
                        info:
                          title: "Nullable ref"
                          version: 1.0.0
                        paths:
                          /thing:
                            get:
                              operationId: getThing
                              responses:
                                "200":
                                  description: OK
                                  content:
                                    application/json:
                                      schema:
                                        $ref: "#/components/schemas/Thing"
                        components:
                          schemas:
                            Upload:
                              type: object
                              required:
                                - url
                              properties:
                                url:
                                  type: string
                            Thing:
                              type: object
                              required:
                                - id
                                - note
                                - upload
                                - uploadNoAllOf
                              properties:
                                id:
                                  type: string
                                note:
                                  type: string
                                  nullable: true
                                upload:
                                  nullable: true
                                  allOf:
                                    - $ref: "#/components/schemas/Upload"
                                uploadNoAllOf:
                                  $ref: "#/components/schemas/Upload"
                                  nullable: true
                    """
            in
            case
                oasString
                    |> Yaml.Decode.fromString yamlToJsonValueDecoder
                    |> Result.mapError Debug.toString
                    |> Result.andThen
                        (\json ->
                            json
                                |> Json.Decode.decodeValue OpenApi.decode
                                |> Result.mapError Debug.toString
                        )
            of
                Err e ->
                    Expect.fail e

                Ok oas ->
                    let
                        genFiles :
                            Result
                                CliMonad.Message
                                { modules :
                                    List
                                        { moduleName : List String
                                        , declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration }
                                        }
                                , warnings : List CliMonad.Message
                                , requiredPackages : FastSet.Set String
                                }
                        genFiles =
                            OpenApi.Generate.files
                                { namespace = [ "Output" ]
                                , generateTodos = False
                                , effectTypes = [ OpenApi.Config.ElmHttpCmd ]
                                , server = OpenApi.Config.Default
                                , formats = OpenApi.Config.defaultFormats
                                , warnOnMissingEnums = True
                                , keepGoing = False
                                , noEnumSort = False
                                , decodeComplete = False
                                }
                                oas

                        moduleAsString :
                            List String
                            -> List { moduleName : List String, declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration } }
                            -> String
                        moduleAsString name modules =
                            modules
                                |> List.filter (\m -> m.moduleName == name)
                                |> List.head
                                |> Maybe.map fileToString
                                |> Maybe.withDefault ""
                    in
                    case genFiles of
                        Err e ->
                            Expect.fail ("Error in generation: " ++ Debug.toString e)

                        Ok { modules } ->
                            let
                                typesFile : String
                                typesFile =
                                    moduleAsString [ "Output", "Types" ] modules

                                jsonFile : String
                                jsonFile =
                                    moduleAsString [ "Output", "Json" ] modules
                            in
                            Expect.all
                                [ \_ -> expectContains ", upload : OpenApi.Common.Nullable Upload" typesFile
                                , \_ -> expectContains ", uploadNoAllOf : OpenApi.Common.Nullable Upload" typesFile
                                , \_ ->
                                    -- Both `upload` and `uploadNoAllOf` have a `null` branch in the decoder
                                    expectOccurrenceCount 2 "Json.Decode.map OpenApi.Common.Present decodeUpload" jsonFile
                                , \_ ->
                                    -- ... and the encoder unwraps the `Nullable`
                                    expectOccurrenceCount 2 "encodeUpload value" jsonFile
                                ]
                                ()


yamlToJsonValueDecoder : Yaml.Decode.Decoder Json.Encode.Value
yamlToJsonValueDecoder =
    Yaml.Decode.oneOf
        [ Yaml.Decode.map Json.Encode.float Yaml.Decode.float
        , Yaml.Decode.map (\_ -> Json.Encode.null) Yaml.Decode.null
        , Yaml.Decode.map Json.Encode.string Yaml.Decode.string
        , Yaml.Decode.map Json.Encode.bool Yaml.Decode.bool
        , Yaml.Decode.map
            (Json.Encode.list identity)
            (Yaml.Decode.list (Yaml.Decode.lazy (\_ -> yamlToJsonValueDecoder)))
        , Yaml.Decode.map
            (\dict -> Json.Encode.object (Dict.toList dict))
            (Yaml.Decode.dict (Yaml.Decode.lazy (\_ -> yamlToJsonValueDecoder)))
        ]


fileToString : { moduleName : List String, declarations : FastDict.Dict String { group : String, declaration : Elm.Declaration } } -> String
fileToString file =
    file.declarations
        |> FastDict.toList
        |> Dict.Extra.groupBy (\( _, { group } ) -> group)
        |> Dict.toList
        |> List.map
            (\( group, decls ) ->
                Elm.group
                    (Elm.comment ("## " ++ group) :: List.map (\( _, { declaration } ) -> declaration) decls)
            )
        |> Elm.file file.moduleName
        |> .contents


expectEqualMultiline : String -> String -> Expect.Expectation
expectEqualMultiline exp actual =
    if exp == actual then
        Expect.pass

    else
        let
            header : String
            header =
                Ansi.Color.fontColor Ansi.Color.blue "Diff from expected to actual:"
        in
        Expect.fail
            (header
                ++ "\n"
                ++ (Diff.diffLinesWith
                        Diff.defaultOptions
                        exp
                        actual
                        |> Diff.ToString.diffToString { context = 4, color = True }
                   )
            )


expectContains : String -> String -> Expect.Expectation
expectContains needle haystack =
    if String.contains needle haystack then
        Expect.pass

    else
        Expect.fail ("Expected output to contain: " ++ needle)


expectOccurrenceCount : Int -> String -> String -> Expect.Expectation
expectOccurrenceCount expected needle haystack =
    let
        actual : Int
        actual =
            haystack
                |> String.indexes needle
                |> List.length
    in
    if actual == expected then
        Expect.pass

    else
        Expect.fail
            ("Expected output to contain "
                ++ String.fromInt expected
                ++ " occurrences of "
                ++ needle
                ++ " but found "
                ++ String.fromInt actual
            )
