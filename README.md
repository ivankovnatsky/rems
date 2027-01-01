# rems

A command-line tool for macOS Reminders.

Started as improvements to [keith/reminders-cli](https://github.com/keith/reminders-cli)
for personal use, later incorporating ideas from [openclaw/remindctl](https://github.com/openclaw/remindctl).

## Features

- Natural language dates ("tomorrow 9am", "next monday", "in 2 days"), ISO 8601, `YYYY-MM-DD`, `MM/DD/YYYY`, `DD-MM-YYYY` and `DD-MM-YY`
- Recurrence support (daily, weekly, biweekly, monthly, yearly, weekdays, weekends, every-3-months, every-6-months, or phrases like "every 2 weeks on sunday")
- Smart filters: today, tomorrow, week, overdue, upcoming, completed
- Reminder lookup by index, title, external ID, or ID prefix (more than one match is an error), or by exact ID with `--id`
- Multiple output formats: plain, table, JSON, TSV, quiet
- Table format with dynamic columns (IDX, LIST, STATUS, CREATED, DONE, DUE, PRI, TITLE) and terminal-width-aware truncation
- Smart output: title truncation disabled when piped to other commands
- Batch complete/uncomplete multiple reminders at once
- Dry-run mode for previewing changes
- Confirmation prompts on delete with `--force` to skip
- List management: create, delete, rename, clean empty lists
- Default list protection (prevents accidental deletion)
- Move reminders between lists
- Sort by due date (default, undated last), creation date, or urgency
- Priority levels (low, medium, high)
- Permission management: status check and access request

## Installation

Runs on macOS 12 or later.

```console
brew install ivankovnatsky/tap/rems
```

On first use macOS asks for access to Reminders. Run `rems auth request` to get the prompt right away.

### Build from source

Needs Swift 6.0 or later (6.1 for `make test`), from Xcode or the Command Line Tools.
Installs to `~/.local/bin`, which must be on your `PATH`:

```console
make build-release
mkdir -p ~/.local/bin
cp .build/release/rems ~/.local/bin/
```

## Usage

```console
# Show all lists
rems lists show

# Show reminders on a list
rems show MyList

# Show a Taskwarrior-like table sorted by urgency
rems show MyList --format table --sort urgency

# Show all reminders across lists, same as `rems show`: titles only, soonest due first, undated last.
# Lists, due dates and priorities are in the table, JSON and TSV formats
rems

# Show notes too, under each reminder
rems --notes

# Show all reminders in a cross-list table
rems show --format table --sort urgency

# Filter reminders (today, tomorrow, week, overdue, upcoming, completed, all)
rems show --filter today
rems show --filter overdue
rems show --filter upcoming

# Add a reminder
rems add MyList Buy milk --due-date tomorrow --priority high

# Add with recurrence
rems add MyList "Take vitamins" --due-date "tomorrow 9am" --repeat daily
rems add MyList "Water plants" --due-date "next sunday" --repeat "every 2 weeks on sunday"

# Add to the default list and print the new reminder, including its externalId
rems add --default-list "Buy milk" --format json

# Add with notes
rems add MyList "Call dentist" --notes "Ask about insurance"

# Complete reminders (supports batch)
rems complete MyList 0 1 2

# Complete with dry-run
rems complete MyList 0 1 --dry-run

# Uncomplete a reminder
rems uncomplete MyList 0

# Edit a reminder
rems edit MyList 0 --due-date "next monday" --priority medium

# Clear due date from a reminder
rems edit MyList 0 --clear-due-date

# Stop a reminder repeating, keeping its due date
rems edit MyList 0 --clear-repeat

# Delete a reminder (prompts for confirmation)
rems delete MyList 0

# Delete without confirmation
rems delete MyList 0 --force

# Move a reminder between lists
rems move SourceList 0 TargetList

# Create a list on move if it doesn't exist
rems move SourceList 0 NewList --create

# List management
rems lists new MyNewList
rems lists rename OldName NewName
rems lists delete EmptyList --force

# Clean up all empty lists
rems lists clean
rems lists clean --dry-run

# Check authorization status
rems auth status

# Request Reminders access
rems auth request

# JSON output
rems show MyList --format json

# Table output
rems show MyList --format table

# TSV output for scripting
rems show --format tsv

# Quiet mode (counts only)
rems show --format quiet
```

## Scripting

`edit`, `delete`, `complete` and `uncomplete` take `--id` with the full `externalId`
from the JSON output, without a list name. It never falls back to a prefix or title:

```console
rems edit --id "$id" --due-date 2030-01-31 --notes "Updated"
rems complete --id "$id"
rems complete --id "$repeating_id" --occurrence 2030-01-31
rems delete --id "$id" --force
rems delete --id "$repeating_id" --series --force
```

- With `edit --id`, any other plain arguments become the new title.
- JSON has the due date in local time as `dueDay` (`YYYY-MM-DD`), `dueTime` (`HH:MM` or null) and `allDay`.
- Errors go to stderr with a non-zero exit code. So does a delete that is cancelled, or that needs confirmation without a terminal (use `--force`).
- `--repeat` takes every N days, weeks, months or years. Only weekly rules can name weekdays. Other phrases are rejected.
- Numeric dates in any other form (`2030 - 02 - 20`, `01.02.2030`), impossible ones (`2030-02-30`) and text around a date are rejected. Dates in words are not checked: `Feb 30 2030` becomes March 2.
- An index counts every reminder on the list, completed ones too, so it means the same reminder in every command and `show` can skip numbers. Adding or deleting reminders can shift it, so scripts should use `--id`.
- An exact title wins over a partial one, completed reminders included. If it is already in the requested state, `complete` and `uncomplete` say so and exit 0, as with `--id`. `edit`, `delete` and `move` fail unless `--include-completed` is given.
- An ID prefix shared by completed and open reminders is an error.
- A list name matches exactly first, then ignoring case. More than one match is an error, so lists with the same name can't be picked by name: use `--id`, or rename one in Reminders.app.
- A new due date moves the alert at the due time and keeps other alerts. Making it all-day drops alerts relative to the due time, and `--clear-due-date` drops all but location alerts and the repeat rule. Both warn on stderr, with `--dry-run` too.
- `--repeat` needs a due date.
- A new due date moves the start date too if both were the same or the start would be after it. An earlier start stays.
- Completing a repeating reminder keeps its ID open on the next date. The finished occurrence becomes a new completed reminder with its own ID and no repeat rule. This is what EventKit does; ticking in the Reminders app or on a phone is not tested.
- `complete` needs `--occurrence` with the current due day (`dueDay`) for a repeating reminder picked by ID or ID prefix. A different day is an error, so a retry can't complete the next occurrence.
- `--occurrence` compares only the day, so it can't tell apart two occurrences on the same day.
- `delete` needs `--series` for an open repeating reminder picked by ID or ID prefix, because it deletes the whole series.
- `edit --completion-date` refuses an open repeating reminder picked by ID or ID prefix, because it would complete it. Use `complete` with `--occurrence` and `--completion-date`.
- If Reminders doesn't answer a read in 30 seconds, the command fails.
- EventKit doesn't return reminder URLs, so JSON output takes them from Apple's private Reminders database, opened read-only.

## Repo setup

Create repo:

```console
gh repo create ivankovnatsky/rems --public --disable-wiki \
  --description "Command-line tool for macOS Reminders"
git push -u origin main
```

## Credits

This project merges features from two macOS Reminders CLI tools:

- [keith/reminders-cli](https://github.com/keith/reminders-cli) — the original tool providing core Reminders integration, natural language dates, and the foundation this project builds on
- [openclaw/remindctl](https://github.com/openclaw/remindctl) — batch operations, dry-run mode, multiple output formats, list rename, and permission management

## License

MIT
