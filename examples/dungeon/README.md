# The Lantern Below

A text adventure written in ClassyC and built with `cyborg`. You are a
surveyor sent to map the tidal island of Saint Vesper. The tide has cut off
the causeway behind you, and the abbey's astronomers left their orrery
somewhere underground.

```sh
cd examples/dungeon
../../bin/cyborg run                     # play it in the JIT
../../bin/cyborg run -- --ascii          # options go after --
../../bin/cyborg build --release         # native: .cyborg/build/release/dungeon
./test.sh                                # the walkthrough, JIT and native
```

The game reads commands from stdin, so `cyborg run < walkthrough.txt` plays
the whole thing. (The walkthrough spoils every puzzle.)

## Playing

```
> take the lantern and the rope. go north then light lantern with tinderbox
> put all except journal in sarcophagus
> n, e, x slab, pry it with bar
> map
```

- **Several commands on a line**, separated by `.`, `;`, `then`, or a comma
  followed by a verb or a direction.
- **A decent vocabulary:** about 200 verb words and phrases ("pick up",
  "turn on", "blow out", "look under", "climb down"), directions and their
  abbreviations, `back`, and the usual `i`, `x`, `l`, `z`, `g`.
- **Several objects:** `and` and commas join noun phrases; `all` and
  `everything` take an `except` or `but`; `it` means the last thing you
  mentioned.
- **Prepositions:** `with`, `using`, `in`, `into`, `on`, `to`, `from` and
  others introduce a second object.
- **Questions back:** when a word fits two things, the game asks which,
  and you can answer with just the distinguishing word (`gull`).
- **Unknown words** are named in the error ("I don't know the word ...").

`MAP` draws the rooms you've seen on the current level, using box-drawing
characters (`--ascii` for plain ones). `MAP ALL` draws every level. You need
the survey journal to read the map.

```
   ┌─────────┐   ┌─────────┐   ┌─────────┐   ╔═════════╗
   │ Library │───│ Scribes │───│Cloister▼│───║ Chapel ▼║
   └─────────┘   └─────────┘   └─────────┘   ╚═════════╝
```

`SAVE` and `RESTORE` use `lantern.sav` in the current directory (`--save
FILE` to change it). `HINT` gives the next step. There are 100 points.

Options: `--no-color`, `--color`, `--ascii`, `--world FILE`, `--save FILE`,
`--llm URL`.

The parser is forgiving. It fixes slips of the keyboard (`take burd` is
taken as `take bird`, and says so), ignores lead-ins like "I want to", "let me"
and "could I", and knows `USE X ON Y` for the tools. Failures and silliness
(eating the gull, kissing the slab, walking into walls, dancing) get dry
replies from the `[quips]` table in `world.toml`, said in turn; a key like
`not_food_gull` beats plain `not_food` for that item.

## Talking to the journal

Your survey journal has opinions. Anything the parser can't use goes to it:

```
> hello
The journal: Hello yourself. Three days on this rock and you're greeting
stationery.
> ask journal about the monks
```

On its own the game answers small talk from the `[[banter]]` table in
`world.toml`: greetings, thanks, swearing, `xyzzy`. Each entry lists words or
phrases and replies that take turns, optionally only in one room.

With a small language model the journal does two more things:

- **Reads sentences as commands.** The model picks a verb and nouns from what
  the parser knows and what's in view, a few rules repair its guess (a verb
  word in your own sentence wins, "the iron thing" means the bar you carry),
  and the result runs as if you'd typed it, echoed so you learn the words:

  ```
  > could I maybe lever that big stone up with the iron thing?
  (pry slab with bar)
  You jam the flat end of the iron bar into the gap ...
  ```

- **Answers anything else in character**, knowing the room, what you carry,
  and no more about the puzzles than `HINT` would say.

The journal also knows what you've been up to: the last few things the game
told you off for, points scored and rooms entered go into its prompt, so it can
bring up the gull you tried to pick up. The model labels each sentence it reads
(a command, a question, small talk, an insult, a feeling, or nonsense), and the
label sets the journal's tone. `LANTERN_DEBUG=1` shows the label and the events;
`LANTERN_DEBUG=2` also shows the facts sent with each remark.

The model never changes the game directly: what it proposes goes through the
parser and the verbs like typed input. Any server with the OpenAI chat API
works. With [llama.cpp](https://github.com/ggml-org/llama.cpp):

```sh
llama-server -hf ggml-org/gemma-3-1b-it-GGUF:Q4_K_M --port 8090   # 806 MB
../../bin/cyborg run -- --llm http://127.0.0.1:8090              # or LANTERN_LLM=...
```

Gemma 3 1B (Q4) answers in under a second on an 18-core ARM CPU, and reads
commands well enough; the 270M model (`ggml-org/gemma-3-270m-it-GGUF`, 292 MB) is
chattier but often misreads commands. If the server stops answering, the
journal says so once and the game plays on without it.

## The code

| File | |
|---|---|
| `data/world.toml` | rooms (with map positions), exits and the flags that gate them, items, text |
| `src/game.h` | the model: `Room`, `Exit`, `Item`, `Game`, `Command` |
| `src/world.cy` | loads the world with `toml.h` and checks every reference; save and restore as TOML |
| `src/parser.cy` | tokenizer, verb and phrase tables, splitting a line into commands and noun phrases |
| `src/verbs.cy` | room descriptions, finding objects, the verbs and the puzzles |
| `src/map.cy` | the map: a character grid rendered to box-drawing text |
| `src/chat.cy` | the journal: canned banter, reading sentences as commands with a model, and its replies |
| `test/fake-llm.cy` | a stand-in for llama-server that `test.sh` runs, to test the model path without a model |
| `src/text.cy` | paragraphs wrapped to the terminal width; ANSI colour on a terminal |
| `src/main.cy` | options, finding the world file, the command loop, `again` |

The world is data. Rooms, exits, items, descriptions, and the flags that open
an exit or add a line to a room's text all live in `world.toml`. A new room is
a table, and it appears on the map at its `pos`. The puzzles that need code
(levering the slab, the bell, the gull, the valve, the orrery) are in
`verbs.cy`.

The game finds `data/world.toml` in the current directory, beside the
executable, or up to four directories above it, so the native binary in
`.cyborg/build/release/` finds the source tree's copy. `--world` or
`$LANTERN_WORLD` names another file.
