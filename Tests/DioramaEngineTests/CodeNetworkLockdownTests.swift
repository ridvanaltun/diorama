import DioramaCore
import Testing

@Suite struct CodeNetworkLockdownTests {
    let network = LockdownPreset.network

    @Test func findsOutsideCallsInCode() {
        #expect(network.networkCall(inCode: #"const r = await fetch("https://www.withregen.com/terms", {headers: {}}); console.log(await r.text())"#) == "fetch()")
        #expect(network.networkCall(inCode: "import requests\nprint(requests.get('https://example.com').text)") == "requests")
        #expect(network.networkCall(inCode: "from urllib.request import urlopen\nurlopen('https://web.archive.org/cdx/search/cdx?url=x')") == "urllib")
        #expect(network.networkCall(inCode: #"const https = require("https"); https.get("https://a.example.org/x")"#) == "node http")
        #expect(network.networkCall(inCode: #"axios.get(`https://${host}/api`)"#) == "axios")
        // A call with no address in sight could go anywhere.
        #expect(network.networkCall(inCode: "const r = await fetch(url)") == "fetch()")
        // Mixed: one outside address is enough.
        #expect(network.networkCall(inCode: #"await fetch("http://localhost:3000"); await fetch("https://example.com")"#) == "fetch()")
    }

    @Test func allowsLocalCallsAndPlainCode() {
        #expect(network.networkCall(inCode: #"const r = await fetch("http://localhost:3000/api/users")"#) == nil)
        #expect(network.networkCall(inCode: "import requests\nrequests.post('http://127.0.0.1:8000/items', json={})") == nil)
        #expect(network.networkCall(inCode: #"fetch("http://[::1]:8080/")"#) == nil)
        #expect(network.networkCall(inCode: #"fetch("http://192.168.1.20/status"); fetch("http://db:5432"); fetch("http://app.test/x")"#) == nil)
        #expect(network.networkCall(inCode: #"http.client.HTTPConnection("localhost", 8080)"#) == nil)
        #expect(network.networkCall(inCode: "const x = [1, 2, 3].map(n => n * 2); console.log(x)") == nil)
        #expect(network.networkCall(inCode: "// see https://example.com for the algorithm\nconst y = 2") == nil)
        // Only network lockdown checks code.
        #expect(LockdownPreset.browser.networkCall(inCode: #"fetch("https://example.com")"#) == nil)
        #expect(LockdownPreset.none.networkCall(inCode: #"fetch("https://example.com")"#) == nil)
    }

    @Test func findsCallsInInlineInterpreterCode() {
        #expect(network.networkCall(inShell: #"node -e 'fetch("https://example.com").then(r => r.text()).then(console.log)'"#) == "fetch()")
        #expect(network.networkCall(inShell: "python3.12 -c \"import urllib.request; print(urllib.request.urlopen('https://example.com').read())\"") == "urllib")
        #expect(network.networkCall(inShell: "python3 - <<'EOF'\nimport requests\nprint(requests.get('https://example.com').text)\nEOF") == "requests")
        #expect(network.networkCall(inShell: #"node -e 'fetch("http://localhost:5173")'"#) == nil)
        // Without an interpreter, words like fetch are just text.
        #expect(network.networkCall(inShell: #"git log --grep "fetch(""#) == nil)
        #expect(network.networkCall(inShell: "grep -rn 'requests.get' src") == nil)
    }

    @Test func localHosts() {
        for host in ["localhost", "127.0.0.1", "127.1.2.3", "::1", "[::1]", "0.0.0.0", "10.0.0.5", "172.20.1.1", "192.168.0.1", "api", "my.local", "web.localhost", "app.test", "host.docker.internal"] {
            #expect(LockdownPreset.isLocal(host: host), "\(host)")
        }
        for host in ["example.com", "web.archive.org", "8.8.8.8", "172.32.0.1", "${host}", "localhost.evil.com"] {
            #expect(!LockdownPreset.isLocal(host: host), "\(host)")
        }
    }
}
