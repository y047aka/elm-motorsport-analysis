module TestDriver exposing (named)

{-| A driver for a test, out of the string the timing feed names them by.
-}

import Motorsport.Driver as Driver exposing (Driver)
import PersonName.Parse exposing (fromUppercasedSurname)


{-| A driver named the way the source data spells a name. Fails the test when the string has
no surname in it.
-}
named : String -> Driver
named fullName =
    case fromUppercasedSurname fullName of
        Just person ->
            Driver.fromName person

        Nothing ->
            Debug.todo ("no driver named " ++ fullName)
