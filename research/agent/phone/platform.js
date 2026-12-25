// What Pi expects from a browser and JavaScriptCore doesn't have. Swift adds `query`, `random` and `failed`.
globalThis.performance ??= { now: Date.now }
globalThis.structuredClone ??= value => value === undefined ? undefined : JSON.parse(JSON.stringify(value))
globalThis.queueMicrotask ??= work => { Promise.resolve().then(work) }
globalThis.crypto ??= {
  getRandomValues(bytes) { bytes.set(random(bytes.length)); return bytes }
}
globalThis.TextEncoder ??= class {
  encode(text = "") {
    const bytes = unescape(encodeURIComponent(String(text).toWellFormed()))
    return Uint8Array.from(bytes, c => c.charCodeAt(0))
  }
}
globalThis.TextDecoder ??= class {
  decode(bytes = []) { return decodeURIComponent(escape(Array.from(bytes, c => String.fromCharCode(c)).join(""))) }
}

// Pi lets everything else finish between two commits. Swift calls `later` until nothing is left.
const waiting = []
globalThis.setImmediate ??= work => { waiting.push(work) }
globalThis.later = () => { waiting.shift()?.(); return waiting.length > 0 }

class Signal {
  aborted = false
  #listeners = new Set()
  addEventListener(_, listener) { this.#listeners.add(listener) }
  removeEventListener(_, listener) { this.#listeners.delete(listener) }
  throwIfAborted() { if (this.aborted) throw this.reason }
  abort(reason = new Error("Aborted")) {
    if (this.aborted) return
    this.aborted = true
    this.reason = reason
    for (const listener of this.#listeners) listener({ type: "abort", target: this })
    this.#listeners.clear()
  }
  static any(signals) {
    const either = new Signal()
    for (const signal of signals) {
      if (signal.aborted) either.abort(signal.reason)
      else signal.addEventListener("abort", () => either.abort(signal.reason))
    }
    return either
  }
}
globalThis.AbortSignal ??= Signal
globalThis.AbortController ??= class {
  signal = new Signal()
  abort(reason) { this.signal.abort(reason) }
}
