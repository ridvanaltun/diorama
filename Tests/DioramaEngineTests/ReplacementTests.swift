import DioramaCore
import DioramaEngine
import Foundation
import Testing

@Suite struct ReplacementTests {
    func apply(_ r: [Replacement], _ texts: [String]) -> Redactor.Result { Redactor.apply([], replacements: r, to: texts) }

    @Test func replacesEveryOccurrenceLiterally() {
        let r = apply([Replacement(find: "30 derece", with: "5 derece")], ["Bugün 30 derece. Yarın da 30 derece."])
        #expect(r.texts == ["Bugün 5 derece. Yarın da 5 derece."])
        #expect(r.summary == "replaced “30 derece” → “5 derece” ×2")
        // Regex characters in a literal find, and $ in a literal replacement, stay literal.
        #expect(apply([Replacement(find: "a.b (x)", with: "$1 cost")], ["a.b (x) and aXb (x)"]).texts == ["$1 cost and aXb (x)"])
    }

    @Test func optionsWholeWordsCaseFirstOnlyAndRegex() {
        #expect(apply([Replacement(find: "30", with: "5", wholeWord: true)], ["30 and 300 and 30."]).texts == ["5 and 300 and 5."])
        #expect(apply([Replacement(find: "derece", with: "°", ignoreCase: true)], ["Derece DERECE derece"]).texts == ["° ° °"])
        #expect(apply([Replacement(find: "x", with: "y", firstOnly: true)], ["a", "x x", "x"]).texts == ["a", "y x", "x"], "first in the whole result")
        #expect(apply([Replacement(find: #"v(\d+)\.(\d+)"#, with: "v$1.9", regex: true)], ["v2.3 and v10.1"]).texts == ["v2.9 and v10.9"])
        #expect(apply([Replacement(find: "missing", with: "x")], ["nothing here"]).total == 0)
    }

    @Test func redactionRunsFirst() {
        let r = Redactor.apply([RedactSpec(presets: [], patterns: ["secret-[0-9]+"])], replacements: [Replacement(find: "secret", with: "public")],
                               to: ["secret-42 and secret"])
        #expect(r.texts == ["[REDACTED:custom] and public"])
        #expect(r.summary == "redacted 1 match (custom ×1); replaced “secret” → “public” ×1")
    }
}

@Suite struct LockdownMatcherTests {
    @Test func findsNetworkCommandsAnywhereInAShellLine() {
        let l = LockdownPreset.network
        for (cmd, program) in [("curl https://x", "curl"), ("cd app && curl -s x", "curl"), ("/usr/bin/curl x", "curl"), ("FOO=1 sudo wget x", "wget"),
                               ("cat f | nc host 80", "nc"), ("echo $(curl x)", "curl"), ("time curl x", "curl"), ("(lynx -dump x)", "lynx")] {
            #expect(l.blockedProgram(in: cmd) == program, "\(cmd)")
        }
        for cmd in ["echo curl", "grep curl notes.txt", "git status", "ls -la", "python3 script.py"] {
            #expect(l.blockedProgram(in: cmd) == nil, "\(cmd)")
        }
        #expect(LockdownPreset.none.blockedProgram(in: "curl x") == nil)
    }

    @Test func findsNetworkCommandsBehindWrappers() {
        let l = LockdownPreset.network
        for cmd in ["timeout 10 curl https://x", "timeout -s KILL 5s curl x", "nice curl x", "nice -n 5 curl x", "sudo -u root curl x",
                    "sudo --user root -E curl x", "sudo -n curl x", "stdbuf -oL curl x", "ionice -c 2 -n 0 curl x", "/usr/bin/env curl x",
                    "env -u HOME FOO=1 curl x", "bash -c 'curl x'", "sh -lc \"curl x\"", "bash -o pipefail -c 'curl x'", "xargs -n 1 curl",
                    "taskset 0x3 curl x", "sudo timeout 10 nice -n 5 curl x", "eval \"curl x\""] {
            #expect(l.blockedProgram(in: cmd) == "curl", "\(cmd)")
        }
        for cmd in ["command -v curl", "type curl", "timeout 10 grep curl notes.txt", "sudo -u root git status", "bash script.sh", "nice -n 5 make"] {
            #expect(l.blockedProgram(in: cmd) == nil, "\(cmd)")
        }
    }

    @Test func browserLockdownFindsBrowsersInTheShell() {
        let l = LockdownPreset.browser
        for (cmd, program) in [
            ("open https://example.com", "open"), ("cd x && open -a Safari index.html", "open"), ("open -a \"Google Chrome\" http://x", "open"),
            ("open -b com.google.Chrome page.html", "open"), ("xdg-open https://x", "xdg-open"),
            ("osascript -e 'tell application \"Safari\" to open location \"https://x\"'", "osascript"),
            ("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --dump-dom https://x", "Google Chrome"),
            ("chromium --headless --dump-dom https://x", "chromium"), ("npx playwright screenshot https://x out.png", "playwright"),
            ("npx -p playwright playwright open x", "playwright"), ("sudo -u me firefox https://x", "firefox"), ("bash -c 'open https://x'", "open"),
        ] {
            #expect(l.blockedProgram(in: cmd) == program, "\(cmd)")
        }
        for cmd in ["open .", "open README.md", "open -a Finder .", "osascript -e 'display notification \"done\"'", "ls /Applications/Google Chrome.app",
                    "grep chrome notes.txt", "npx tsc", "curl https://x", "echo https://x"] {
            #expect(l.blockedProgram(in: cmd) == nil, "\(cmd)")
        }
        // `all` blocks both kinds; `network` doesn't touch browsers.
        #expect(LockdownPreset.all.blockedProgram(in: "curl x") == "curl")
        #expect(LockdownPreset.all.blockedProgram(in: "open https://x") == "open")
        #expect(LockdownPreset.network.blockedProgram(in: "open https://x") == nil)
    }

    @Test func browserLockdownFindsBrowserMCPTools() {
        for tool in ["mcp__claude-in-chrome__navigate", "mcp__Claude_Browser__computer", "mcp__playwright__browser_navigate",
                     "mcp__plugin_playwright_playwright__browser_click", "mcp__puppeteer__puppeteer_screenshot", "mcp__chrome-devtools__new_page",
                     "mcp__remote-devices__Claude_Browser__navigate"] {
            #expect(LockdownPreset.browser.blockedTool(tool) == tool, "\(tool)")
            #expect(LockdownPreset.all.blockedTool(tool) == tool, "\(tool)")
            #expect(LockdownPreset.network.blockedTool(tool) == nil, "\(tool)")
        }
        for tool in ["WebFetch", "Bash", "mcp__github__search_code", "mcp__chromadb__query", "mcp__claude-artifacts__publish_version", "Read"] {
            #expect(LockdownPreset.browser.blockedTool(tool) == nil, "\(tool)")
        }
        #expect(LockdownPreset.browser.disallowedTools.contains("mcp__claude-in-chrome"))
        #expect(!LockdownPreset.browser.disallowedTools.contains("Bash(curl:*)"))
        #expect(Set(LockdownPreset.all.disallowedTools) == Set(LockdownPreset.network.disallowedTools + LockdownPreset.browser.disallowedTools))
        // Stored and passed by raw value, so existing values keep working.
        #expect(LockdownPreset(rawValue: "network") == .network && LockdownPreset(rawValue: "all") == .all)
    }
}
