---
title: Using AI assistants
description: Give a coding assistant what it needs to write correct zokor code: a one-page guide, a compact API list and Markdown versions of every page.
---

zokor and slang are young, so an assistant will not know them well from training. Give it these first.

| File | What it is |
|---|---|
| [llms-small.txt](/llms-small.txt) | zokor on one page. Every example in it is a whole program that is compiled and run by zokor's tests. |
| [api.txt](/api.txt) | Every public function and type, one line each |
| [api.json](/api.json) | The same, for programs |
| [llms.txt](/llms.txt) | A list of these pages |
| [llms-full.txt](/llms-full.txt) | All of these pages in one file |

slang has its own `llms-small.txt`. The assistant should read that one first, because zokor's assumes it.

A prompt that works well:

```text
Read https://slang.dolphlabs.com/llms-small.txt and then
https://zokor.dolphlabs.com/llms-small.txt. Look functions up in
https://zokor.dolphlabs.com/api.txt before using them.
```

Every page on this site also has a Markdown version. Use the button at the top of the page, or replace the page's address ending with `.md`.

## In your project

Projects made by `zokor new` include an `AGENTS.md` with the project's rules. Ask the assistant to run `make check` before it says it is done.
