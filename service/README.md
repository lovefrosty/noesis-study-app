# Private iPad tutor relay

The Node service accepts authenticated turns on loopback port 8789 and streams newline-delimited JSON. It holds the provider key on the owner’s host. It keeps no notebook database, conversation log or uploaded files. Each tester token permits one simultaneous turn and 60 turns per UTC day per process. Restarting the process resets that counter. Set a provider spending limit for a hard billing control. Provider retention is governed by the owner’s API agreement.

Install the repository dependencies with npm ci at the repository root. Supply ANTHROPIC_API_KEY through the host's secret manager or an environment variable. ANTHROPIC_MODEL defaults to claude-sonnet-4-6. To issue an individual tester code, run this once in a private terminal and retain the code privately:

```sh
node -e 'const c=require("node:crypto"),t=c.randomBytes(32).toString("base64url");console.log("Tester code",t);console.log("Server hash",c.createHash("sha256").update(t).digest("hex"))'
```

Set NOESIS_TESTER_HASHES to the comma-separated server hashes and run:

```sh
npm run tutor
```

For a Mac-hosted trial, connect the Mac and iPad to the owner's private Tailscale network. Use Tailscale Serve to proxy the loopback port to a private HTTPS address. Choose a free HTTPS port if the Mac already serves another app. Paste the HTTPS base URL and that tester's code into **Noesis → Tutor connection** on the iPad. Keep the Mac awake during tutoring. Removing a hash and restarting revokes that code.

For a hosted trial, run the service behind a same-host TLS reverse proxy that disables response buffering and request-body logging. Keep the Node port private. The client rejects HTTP and redirects. Tokens live in the iPad's device-only Keychain. A connection timeout or interrupted stream keeps the original question and crop for retry. Automated observation sends only changed selected work and has a pause control.
