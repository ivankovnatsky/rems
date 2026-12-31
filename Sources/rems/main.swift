import RemsLibrary

do {
    var command = try CLI.parseAsRoot()

    if !CLI.commandSkipsAccess(command) {
        try Reminders.ensureAccess()
    }

    try command.run()
} catch {
    CLI.exit(withError: error)
}
