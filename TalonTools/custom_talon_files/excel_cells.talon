app.exe: EXCEL.EXE
--
# Cell names with the Talon alphabet: 'cell bat nine' -> B9, 'cell air bat twelve' -> AB12

### cells
cell <user.letters> <user.number_string>:
    insert(user.formatted_text(letters, "ALL_CAPS"))
    insert(number_string)
cell <user.letters> <user.number_string> (through | to) <user.letters> <user.number_string>:
    insert(user.formatted_text(letters_1, "ALL_CAPS"))
    insert(number_string_1)
    insert(":")
    insert(user.formatted_text(letters_2, "ALL_CAPS"))
    insert(number_string_2)

### absolute
absolute cell <user.letters> <user.number_string>:
    insert("$")
    insert(user.formatted_text(letters, "ALL_CAPS"))
    insert("$")
    insert(number_string)
absolute cell <user.letters> <user.number_string> (through | to) <user.letters> <user.number_string>:
    insert("$")
    insert(user.formatted_text(letters_1, "ALL_CAPS"))
    insert("$")
    insert(number_string_1)
    insert(":$")
    insert(user.formatted_text(letters_2, "ALL_CAPS"))
    insert("$")
    insert(number_string_2)
toggle absolute | absolute toggle: key(f4)

### columns and rows
column <user.letters>:
    insert(user.formatted_text(letters, "ALL_CAPS"))
    insert(":")
    insert(user.formatted_text(letters, "ALL_CAPS"))
column <user.letters> (through | to) <user.letters>:
    insert(user.formatted_text(letters_1, "ALL_CAPS"))
    insert(":")
    insert(user.formatted_text(letters_2, "ALL_CAPS"))
row <user.number_string>:
    insert("{number_string}:{number_string}")
row <user.number_string> (through | to) <user.number_string>:
    insert("{number_string_1}:{number_string_2}")

### go to
go cell <user.letters> <user.number_string>:
    key(ctrl-g)
    sleep(200ms)
    insert(user.formatted_text(letters, "ALL_CAPS"))
    insert(number_string)
    key(enter)
go cell <user.letters> <user.number_string> (through | to) <user.letters> <user.number_string>:
    key(ctrl-g)
    sleep(200ms)
    insert(user.formatted_text(letters_1, "ALL_CAPS"))
    insert(number_string_1)
    insert(":")
    insert(user.formatted_text(letters_2, "ALL_CAPS"))
    insert(number_string_2)
    key(enter)

### table selection (cursor must be inside a table)
grab column | select column: key(ctrl-space)
grab full column | select full column: key(ctrl-space ctrl-space)
grab row | select row: key(shift-space)
grab table | select table: key(ctrl-a)
grab full table | select full table: key(ctrl-a ctrl-a)
