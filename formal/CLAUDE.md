# Instructions for the formal folder

These rules apply to every session that works in `formal/`.

## Writing style

- A list of two or three items stays on one line.
- A list of more than three items goes one item per line, with the opening bracket on the first line and a leading comma on every line after the first, as in this Lean example:

```
let actions : List Action :=
    [ .openDoor
    , .closeDoor
    , .allowDrive
    , .revokeDrive
    , .confirm
    ]
```

- Project files are written in English. Chat replies follow the language of the person.

## Comments in Lean

- Prefer single-line comments that start with `--`.
- Use a `/-- ... -/` doc comment only on a declaration whose purpose is not clear from its name.
- In comments, start a new line after each full stop and each colon.

## Line length

- Prefer lines of at most 60 characters.
