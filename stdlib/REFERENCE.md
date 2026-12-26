# ToyLang Standard Library

## `std.string`

String utility functions.

### `std.string.length[value: String] -> Int`

Returns the length of a string, computed from UTF-8 codepoints.

```toy
import std.string as string

string.length["café"] # prints 4
```

### `std.string.at[value: String, index: Int] -> String`

Returns the one-char string found at index `index` in the input string (computed on UTF-8 codepoints).

```toy
import std.string as string

string.at["café", 2] # prints "f"
```

### `std.string.slice[value: String, from: Int, to: Int] -> String`

Returns the substring found between index `to` (included) and `from` (excluded) in the input string (computed on UTF-8 codepoints).

```toy
import std.string as string

string.slice["café", 1, 3] # prints "af"
```
