# starfall_express

A Starfall library for the [Express](https://github.com/CFC-Servers/gm_express) service.

## Limits

- **Message names:** up to 64 bytes.
- **Default rate limit:** 2 message burst, 1 message per second sustained. Use `express.canSend()` before sending.
- **Payload values:** only types Express/SFS can encode:
  - `nil`, `boolean`, `number`, `string`
  - plain tables (array, hash, or mixed; nested)
  - `Entity` (and `Weapon`, `Vehicle`, `NPC`, `NextBot`)
  - `Player`, `Vector`, `Angle`, `Matrix`, `Color`
- **Rejected values:** `functions`, `threads`, unsupported userdata, and any value Express cannot encode.
- **Recursion:** cyclic tables (including cycles through table keys) are rejected.
- **Nesting:** tables deeper than 128 levels are rejected.
- **Recipients (server):** a single `Player`, a non-empty list of `Player`s, or `nil` to broadcast.
