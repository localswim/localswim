# localswim

A local swimlane board for organizing work. V2 serves the workspace and its boards
through one loopback service and port.

**[Roadmap and scope](ROADMAP.md)**

[v2.0.0 release and acceptance](docs/releases/v2.0.0.md)

## Getting started

Use Go 1.27 to build the service and CLI.

For a console-free Windows installation, see [Run localswim V2 independently on Windows](docs/windows-operations.md).

```powershell
go build -o localswim.exe ./cmd/localswim
```

Set `LOCALSWIM_HUMAN_TOKEN` and `LOCALSWIM_BOT_TOKEN` in the server's environment.
Use distinct random base64url values of at least 32 bytes for each server start.
Start the service with a fresh data directory.

```powershell
.\localswim.exe serve C:\absolute\path\to\fresh-v2-data 0
```

Supply positional `PORT` to select a port, or use `0` (the default) to choose an
available port automatically. The service prints its local URL. In your CLI
terminal, set `LOCALSWIM_URL` to that URL and `LOCALSWIM_TOKEN` to the chosen
Human or Bot token. `service status` reports the actual listening port.
The server listens on IPv4 `127.0.0.1`. The UI and API accept either
`localhost:<port>` or `127.0.0.1:<port>`. An `Origin` header, when supplied, must
match the requested `Host`. The CLI accepts either
loopback address in `LOCALSWIM_URL` and connects to numeric loopback internally.

```powershell
.\localswim.exe board create name "Personal"
.\localswim.exe board list
.\localswim.exe workspace info
.\localswim.exe --help
```

The name-only command creates a board with the generic five-lane workflow and P2
Normal. Add `--preset terry` to create a board with Terry's workflow.

```powershell
$terry = .\localswim.exe board create --preset terry name "Terry workflow" | ConvertFrom-Json
```

The preset adds Blocked and Needs Terry, uses P0 through P5 with P3 Normal,
and assigns new cards to Bot by default. It enables dependency reorder in Backlog
and Human bulk approval in Ready For Review. Terry and Bot can create cards in
Backlog, Ready For Work, Blocked, and Needs Terry. Terry alone can move a card
from Ready For Review to Completed.

Use `board create json definition.json` with a `workflow` object to define
custom lanes, priorities, and grants. Lane ordering and triage use each
priority's numeric `rank`. For the Terry preset the rank equals the P-number.
Commands that read JSON require a file path or `-` for standard input.

Use `policy grant` to add one creation or movement grant. Read the revision and
user IDs with `board get` and the lane IDs with `board get --view lanes`.
For example, to allow Bot to move cards directly from Backlog to Ready For
Review on a Terry board, use the default owner's ID and those two lane UUIDs.

```powershell
$board = .\localswim.exe board get $terry.id | ConvertFrom-Json
$lanes = (.\localswim.exe board get --view lanes $terry.id | ConvertFrom-Json).lanes
$backlog = ($lanes | Where-Object key -eq backlog).id
$review = ($lanes | Where-Object key -eq ready_for_review).id
.\localswim.exe policy grant $board.id move $board.revision $board.default_owner_id $backlog $review
```

For a creation grant, use `policy grant BOARD_ID create REVISION USER_ID LANE_ID`.
A stale board revision refuses the edit. For multiple grants, use
`policy grant BOARD_ID json grants.json` with `create_grants` and/or `move_grants`
arrays. The service checks both the board and policy validators on every grant
and preserves the other grants and default priority.

Board-scoped CLI operations take `BOARD_ID` before their object selector. Card
selectors accept `CARD_ID` or `TICKET`. Use
`relationship remove BOARD_ID RELATIONSHIP_ID` to remove a relationship by ID,
or `relationship remove BOARD_ID SOURCE_TICKET KIND TARGET_TICKET` to remove a
ticket-based edge. ID removal checks board membership, and optional
`--revision N` checks the relationship revision.

Each card ID belongs to exactly one board. CLI and UI card references include
that board context. REST routes remain UUID-addressed. Board-owned lane,
relationship, attachment, backup, publication, and restoration operations put
`BOARD_ID` before the resource ID.

Export a board with `board export BOARD_ID FILE|-`. Use a new file path, or `-`
for standard output. The default format is JSON.

Use `board verify BOARD_ID` to verify the durable board through the service or
`board verify --data DIRECTORY BOARD_ID` to read the local snapshot offline.
Both forms write the full JSON report to standard output. A valid report exits
with status 0. An invalid report exits with status 1 and includes the issues.
For a board quarantined at startup, the live report is available to the Human
workspace administrator. Its `recovery` field gives `same_id` with a trusted
`revision_floor` or `fresh_only` if same-ID continuity cannot be established.
Use `board recover [-f|--force] BOARD_ID same_id FILE|-` with a verified native snapshot
or ZIP to preserve a trusted identity. Explicit `fresh` mode creates a new board
identity and keeps the original failure available. Whole-board mutations print
an INFO summary and prompt `Continue? [Y/n]`. Press Enter to confirm or use
`-f`/`--force` to skip confirmation for automation. For `FILE` set to `-`,
`--force` is required so the prompt cannot consume binary stdin. Both recovery
modes leave publishing disabled until explicitly enabled, and a successful recovery
prints an INFO line naming the `board publishing enable` command. Inspect `board list` and
verification after an uncertain reply before another attempt.

After an uncertain snapshot commit on an existing board, inspect the saved outcome
with `board export` or `board verify` before attempting another write. The service
pauses writes, board capture, and pending owner notices for the affected board.
If the failed operation could affect shared workspace state, the pause applies to
all boards. Restart verifies the saved outcome against the recovery reference when
present. If a board is quarantined after restart, follow the recovery mode shown by
`board verify`.

After an uncertain creation, restart and inspect `board list`. If you supplied a
UUID in the `id` field with `board create json`, look for that exact UUID. If
you omitted `id`, you may not know the UUID the service generated. Board names
can repeat, so a name match alone cannot establish the outcome or justify a retry.

Add `--data DIRECTORY` before the board ID on `card triage-order`, `card search`,
`card inspect`, or `comment list` to use the same report against the saved
snapshot while the writer is stopped. Add `--prose` to include descriptions
and comments in focused ticket inspection.

Use `activity list --data DIRECTORY BOARD_ID FROM_UTC [TO_UTC]` to inspect
saved activity while the writer is stopped. The optional end defaults to the current
UTC second. Quote supplied inclusive bounds in
`YYYY-MM-DD HH:MM:SS+00:00` format. The report includes sanitized metadata,
event-time tickets, the captured board revision, and the latest retained event
time. Saved reports always mark live coverage as incomplete.

### Verify a board-change notice

After 15 seconds of quiet, an enabled owner notice shows an unquoted board label
with its shortened UUID (`first4...last4`). Resolve the full UUID with
`board list`. A quiet burst shorter than one second has a **Time** line; otherwise
the notice has **Start** and **End** bounds. The **Tickets** line groups operations
and tickets. Timestamps use
`YYYY-MM-DD HH:MM:SS+00:00` format.

Use the resolved board UUID and time values to read sanitized activity, including
each event's `operation_group`.

```powershell
.\localswim.exe activity list $board $from $to
```

For a **Time** line, query from the stated second through two seconds later. For
**Start** and **End**, use the displayed outward-rounded bounds.
Continue with `--cursor` and the same query until pagination is complete. When
the end was omitted, reuse the first response’s `coverage.to` as explicit `TO_UTC`. Check
`coverage.complete` before relying on the interval. For a focused follow-up,
match the card UUID and its ticket at the event, which may differ from its
current ticket. Treat operation groups as triage hints and follow the board's
work and review gates.

[Development and conventions](CONTRIBUTING.md) · [API](docs/openapi.yaml) · [Milestones](milestone-plan.md)
