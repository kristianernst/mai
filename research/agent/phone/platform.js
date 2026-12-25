// JavaScriptCore lacks a few web utilities Pi and TypeBox use for JSON data.
globalThis.performance ??= { now: Date.now }
globalThis.structuredClone ??= value => JSON.parse(JSON.stringify(value))
globalThis.TextEncoder ??= class {
  encode(text = "") {
    const bytes = unescape(encodeURIComponent(String(text).toWellFormed()))
    return Uint8Array.from(bytes, c => c.charCodeAt(0))
  }
}

// TypeBox sets a base even for inline schemas. Juju never loads references.
globalThis.URL ??= class {
  constructor(input, base) {
    const root = "https://json-schema.org/"
    if (input === "." && (base === root || base === root.slice(0, -1))) input = root
    if (input !== root && input !== root.slice(0, -1)) throw new TypeError("Only inline tools are supported")
    this.href = root
  }
}
