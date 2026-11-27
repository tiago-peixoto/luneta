# luneta

Luneta is a privacy-first macOS tool to annotate regions of the screen and turn them into prompts for agents.

## What it does

Luneta lives in a small floating panel and a menu bar item (a crosshair icon).
Press Control-Option-A, or the Annotate screen button, to turn annotation mode on.
In annotation mode, drag a box over any part of any screen.
Luneta captures that region as a PNG, and a comment field opens beside the box.
Type the comment and press Enter: Luneta saves the annotation and leaves annotation mode.
Press Escape instead to discard the selection and leave annotation mode.
Repeat for as many annotations as you need.
The panel lists them in order, and each one can be edited, copied or removed there.

Write the overall ask in the note field at the top of the panel.

Copy prompt puts one text prompt on the clipboard, in the style of lavish-axi feedback:

```
Fix the signup form layout on narrow windows.

Annotations (each refers to a screenshot saved as a PNG file):

1. The button is cut off here
   Image: `/path/to/session/capture-1.png`

2. (no comment)
   Image: `/path/to/session/capture-2.png`
```

The image paths are for agents that can read files on this Mac, such as a coding agent in a terminal.
The images live in Luneta's container folder, which macOS protects.
When another app, for example Terminal, iTerm or VS Code, or an agent running in it, first reads one of these images, macOS asks whether that app may access data from other apps.
You allow each reading app once, and after that macOS does not ask that app again.
An unattended or headless agent cannot answer the prompt, so it cannot read the images until you have allowed its host app.
Saving images to a folder you choose is not built yet.
A remote assistant cannot open a local path, so for web chats use Copy images and paste the pictures into the input.
Copy images puts every image on the clipboard, both as PNG data and as its file.
Many inputs accept only the first image of several, so each annotation also has its own copy button.

Clear deletes the note, the annotations and the session folder with all its images.
Clear only after the agent has read the images, because the prompt points at those files.

## Privacy

All data stays on this Mac.
Luneta makes no network calls, sends no analytics and has no auto-update.
The app runs in the macOS App Sandbox without the network entitlement, so macOS itself refuses any outgoing connection.
Images are written only to a session folder inside the app's temporary directory, `~/Library/Containers/dev.luneta.Luneta/Data/tmp/Luneta/`.
Clear and quitting the app delete that folder, and launching the app deletes anything a crash left behind.
Captures leave out Luneta's own windows, so the panel and the selection overlay never appear in an image.

## Permissions

Capturing a region needs the Screen Recording permission.
The first time annotation mode starts, macOS asks for it.
If it was denied, open System Settings, then Privacy & Security, then Screen & System Audio Recording, and turn on Luneta.
macOS applies the permission only after Luneta restarts, so after you grant it, choose Quit and Reopen in the panel.
`scripts/build-app.sh` signs with the first Apple Development certificate in your keychain, and the permission then survives rebuilds.
To get one, sign in with your Apple ID in Xcode, Settings, Accounts, and choose Manage Certificates.
Without one, the script signs ad hoc, and macOS ties the permission to that exact binary: after each rebuild, grant it again.
The Control-Option-A shortcut needs no permission.
macOS does not tell an app when another app uses the same shortcut, so if one does, both may react to it.
If macOS refuses the shortcut, the panel says so, and the Annotate screen button still works.

## Build and run

Requirements: macOS 15 or later and Xcode with Swift 6.

```sh
scripts/build-app.sh   # builds and signs build/Luneta.app
open build/Luneta.app
swift test             # unit tests: prompt builder, session model, comment field placement
```

## Layout

- `Sources/LunetaCore`: the session model (note, annotations, session folder) and the prompt builder, with no UI code.
- `Sources/Luneta`: the app: panel, menu bar item, global shortcut, selection overlay and screen capture.
- `Resources`: the app's `Info.plist` and sandbox entitlements.

## Not yet built

Voice notes with local transcription are planned and will stay optional.
A transcript will be more text for the note, so it fits the prompt builder without changing its format.
Page and HTML excerpts, file references, pasting directly into other apps, history and settings are also not built yet.
