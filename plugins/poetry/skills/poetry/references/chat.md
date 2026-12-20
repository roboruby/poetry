# poetry chat components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/chat/<name>.md`.

- attachment (`poetry_attachment`): A file or image chip showing its name, type, and size.
- bubble (`poetry_bubble`): A chat message bubble aligned to its sender. [requires: a content block]
- citation (`poetry_citation`): A numbered mark in a sentence that links a claim to its source. [requires: `number:`]
- composer (`poetry_composer`): A chat message form with a growing field and a Send button the server turns into Stop while a reply runs. [requires: `id:`; `url:`]
- markdown (`poetry_markdown`): Text written in Markdown, by a model or a person, rendered safely as prose, a reply still streaming included.
- message (`poetry_message`): A chat row pairing an author and avatar with message content.
- message_scroller (`poetry_message_scroller`): A streaming-aware transcript that keeps the latest message in view. [requires: `id:`]
- sources (`poetry_sources`): The sources a reply cites, numbered, in a disclosure under it. [requires: `with_source`]
- trace (`poetry_trace`): The steps an assistant takes in a turn, one line each, with tool output or reasoning under a disclosure. [requires: `with_step`]
