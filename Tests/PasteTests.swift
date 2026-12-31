import AppKit

// Use a private pasteboard, so tests never type into another app or change the user's clipboard.
@main
struct InsertionTests {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 100))
        editor.isRichText = false
        editor.string = "Message: ...!"
        editor.setSelectedRange(NSRange(location: 9, length: 3))
        var callbacks = 0
        var posts = 0
        var errorMessage: String?
        func complete(_ message: String?) {
            callbacks += 1
            errorMessage = message
        }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func replaceClipboard(_ text: String) {
            board.clearContents()
            precondition(board.setString(text, forType: .string))
        }
        replaceClipboard("original")
        PasteTransaction.send("Hello there", board: board, stillFocused: { true }, post: {
            posts += 1
            precondition(editor.readSelection(from: board, type: .string))
            return true
        }, completion: complete)
        wait(0.4)
        precondition(editor.string == "Message: Hello there!", "Selection was not replaced")
        precondition(posts == 1 && callbacks == 1 && errorMessage == nil)
        wait(1.5)
        precondition(board.string(forType: .string) == "original", "Clipboard was not restored")
        print("AppKit editor inserted at the selection once and restored the previous clipboard.")

        var focused = true
        PasteTransaction.send("wrong field", board: board, stillFocused: { focused }, post: {
            posts += 1
            return true
        }, completion: complete)
        focused = false
        wait(0.3)
        precondition(posts == 1 && callbacks == 2 && errorMessage?.contains("changed") == true)
        precondition(board.string(forType: .string) == "original")

        PasteTransaction.send("lost race", board: board, stillFocused: { true }, post: {
            posts += 1
            return true
        }, completion: complete)
        replaceClipboard("newer")
        wait(0.3)
        precondition(posts == 1 && callbacks == 3 && board.string(forType: .string) == "newer")
        print("Changed focus and changed clipboard both cancelled the pending paste.")

        PasteTransaction.send("ignored", board: board, stillFocused: { true }, post: {
            posts += 1
            return true
        }, completion: complete)
        wait(1.9)
        precondition(callbacks == 4 && posts == 2 && errorMessage?.contains("No paste detected") == true)
        precondition(board.string(forType: .string) == "newer")

        PasteTransaction.send("new text", board: board, stillFocused: { true }, post: {
            posts += 1
            precondition(board.string(forType: .string) == "new text")
            return true
        }, completion: complete)
        wait(0.4)
        replaceClipboard("user copy after paste")
        PasteTransaction.restoreOnExit()
        precondition(callbacks == 5 && posts == 3 && errorMessage == nil)
        precondition(board.string(forType: .string) == "user copy after paste")
        print("Unread paste timed out. A later copy survived cleanup.")
    }
}
