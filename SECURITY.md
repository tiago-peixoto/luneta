# Security policy

## Supported versions

Luneta is at version 0.1.
Only the latest release gets security fixes.

## Reporting a vulnerability

Report a vulnerability privately through GitHub's private vulnerability reporting.
On the repository page, open the "Security and quality" tab and choose "Report a vulnerability".
Do not open a public issue for a vulnerability, because issues are public.

A report is most useful when it says what an attacker can do and gives the steps to reproduce it.
Do not attach screenshots or recordings of private content.

## What counts as a vulnerability

Luneta promises that it does not upload screenshots, recordings, notes or comments.
Anything that breaks that promise is a vulnerability, for example:

- a network connection from the main process, which has no network entitlement;
- an updater request without the user's action, or an update accepted without the required signatures;
- session content or paths sent through Sparkle's updater helper;
- a way for images, recordings or annotation text to leave the session folder, other than through the clipboard when the user copies them;
- a way for Luneta to write or delete files outside its session folders, which sit in `~/Luneta` or directly inside a folder the user chose, other than temporary recording files in its private folder, the report file the user saves with Save Report… or the application replacement the user requests through Sparkle.
