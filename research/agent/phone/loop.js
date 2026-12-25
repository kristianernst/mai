import "./platform.js"
import { runAgentLoop } from "@earendil-works/pi-agent-core"
import { createAssistantMessageEventStream } from "@earendil-works/pi-ai"

// A fresh context per request. Swift owns the provider transcript and credentials.
let event, resume
function ask(request) {
  return new Promise(resolve => {
    event = request
    resume = resolve
  })
}

async function start(definitions) {
  const tools = definitions.map(({ name, description, parameters }) => ({
    name, description, parameters, label: name,
    async execute(id, args) {
      const text = await ask({ tool: name, id, args })
      return { content: [{ type: "text", text }] }
    }
  }))
  const results = []
  function emit(e) {
    if (e.type !== "message_end" || e.message.role !== "toolResult") return
    const { toolCallId, isError, content } = e.message
    // Pi validation failures can quote the original arguments. Keep those local.
    results.push({ id: toolCallId, error: isError, text: isError ? "That call needs other arguments." : content[0].text })
  }
  async function next() {
    const content = await ask({ model: results.splice(0) })
    const reason = content.length ? "toolUse" : "stop"
    const stream = createAssistantMessageEventStream()
    stream.push({ type: "done", reason, message: { role: "assistant", content, stopReason: reason, timestamp: Date.now() } })
    return stream
  }
  await runAgentLoop([], { messages: [], tools }, {
    model: { provider: "native" }, convertToLlm: messages => messages, toolExecution: "sequential",
    // A converted argument can turn a missing target into a real action.
    beforeToolCall({ toolCall, args }) {
      if (JSON.stringify(toolCall.arguments) !== JSON.stringify(args)) return { block: true }
    }
  }, emit, undefined, next)
  event = { done: true }
}

// Only JSON crosses the boundary. All awaited work resumes in Swift.
globalThis.send = json => {
  const value = JSON.parse(json)
  const respond = resume
  event = resume = undefined
  if (respond) respond(value)
  else start(value).catch(() => { event = { failed: true } })
}
globalThis.read = () => JSON.stringify(event)
