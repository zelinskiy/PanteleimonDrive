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

- A long `if then else` is broken before `then` and before `else`:

```
let report :=
    if status.report.belief == .nothing
    then blank status.sender.node
    else status.report
```

- Project files are written in English. Chat replies follow the language of the person.

## Comments in Lean

- A comment that describes a declaration, a field or a constructor is a doc comment `/-- ... -/`. The editor shows only this form on hover; `--` and `/- ... -/` are not shown.

```
/-- The permission table of docs/cargo-bay-model.md,
without faulty marks and the hatch hold. -/
def allowed (cc : CC) : NodeId → Action → Bool
```

- Every theorem and lemma has a doc comment that says briefly what it states and what it is for.
- On other declarations, add a doc comment only if the purpose is not clear from the name.
- Use `--` inside a body or a proof, and for the note at the top of a file.
- In comments, start a new line after each full stop and each colon.

## Line length

- Prefer lines of at most 60 characters.
