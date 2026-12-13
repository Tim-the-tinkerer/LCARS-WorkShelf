# LCARS WorkShelf - One interface. Six stations. An entire workspace.

WorkShelf is the home window for the LCARS macOS suite. It opens File Manager, Notebook, Terminal, Calendar and Clock, Calculator, and Mail as individual windows in one application. Opening an already visible tool brings its window forward.

Use the WorkShelf tiles or the **Station** menu to open tools. **⌥⌘0** returns to WorkShelf. **⌥⌘1–6** open the tools in the order listed above. The **Location Access** panel sends folders directly to File Manager, including its recent folders. The WorkShelf clock and mini calculator are available from the launcher.

## Build on macOS

1. Extract the ZIP and open the **LCARS-WorkShelf** folder.
2. With Xcode 16 or later installed, double-click **Build LCARS WorkShelf.command**.
3. The build opens **LCARSWorkShelf.app**. You can move the built app to Applications and launch it from there.

The app targets macOS 13 or later. From Terminal, use `./build-app.sh --no-launch` to assemble the app without opening it, or `./build-app.sh --debug` for a debug build. SwiftTerm 1.15.0 is included with the project. SwiftPM copies its optional Metal shader into the app for runtime use.

## Existing data and permissions

The tools use the same preferences, Notebook library, Mail cache and mail credential service as the standalone apps. Quit the standalone apps before using the suite so there is only one writer for their data. macOS may ask you to grant WorkShelf access to Contacts, the microphone, Finder automation or an existing Mail Keychain item. For Notebook’s Messages import, use its **Authorize** button or grant WorkShelf Full Disk Access.

Within Terminal, **⌘W** closes the active shell tab and **⇧⌘W** closes the Terminal window. If you use File Manager’s detached displays, open them through the File Manager controls.

The original tool documentation is under **Documentation**.
