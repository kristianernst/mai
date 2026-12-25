import "./platform.js"
import { BACKGROUND_CONTEXT as context } from "@earendil-works/chord/context"
import { createModels } from "@earendil-works/pi-ai/models"
import { createAssistantMessageEventStream } from "@earendil-works/pi-ai/utils/event-stream"
import { validateToolArguments } from "@earendil-works/pi-ai/utils/validation"
import { AssistantEntry, createRegistry, defineExtension, defineTool, Harness, ToolResultEntry, UserEntry } from "@earendil-works/pi-durable"
import { SqliteStorage } from "@earendil-works/pi-durable/storage/sqlite"

// Pi asks for one thing at a time and goes on when Swift hands it over.
let event, resume
const ask = request => new Promise(resolve => { event = request; resume = resolve })

// Swift's database answers at once, but Pi's transactions take a few turns, and nothing may come between.
const statements = {
  async exec(sql) { query(sql, []) },
  async run(sql, ...values) { query(sql, values) },
  async get(sql, ...values) { return query(sql, values)[0] },
  async all(sql, ...values) { return query(sql, values) }
}
let line = Promise.resolve()
function inLine(work) {
  const done = line.then(work)
  line = done.catch(() => {})
  return done
}
async function transaction(work) {
  // Swift stores each of its calls as a whole, so this is a transaction within that one.
  query("SAVEPOINT pi", [])
  try {
    return await work(statements)
  } catch (error) {
    query("ROLLBACK TO pi", [])
    throw error
  } finally {
    query("RELEASE pi", [])
  }
}
const database = { transaction: work => inLine(() => transaction(work)), async close() {} }
for (const [name, run] of Object.entries(statements)) database[name] = (...all) => inLine(() => run(...all))

// The listener's model. Swift makes the request and tells Pi only which calls came back, or the words.
const none = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 }
const model = {
  id: "listener", name: "listener", api: "swift", provider: "swift", baseUrl: "", reasoning: false,
  input: ["text"], cost: none, contextWindow: 0, maxTokens: 0
}
const message = ({ calls, answer }) => ({
  role: "assistant", api: model.api, provider: model.provider, model: model.id, timestamp: Date.now(),
  usage: { ...none, totalTokens: 0, cost: none },
  content: calls.length ? calls.map(call => ({ type: "toolCall", ...call })) : [{ type: "text", text: answer }],
  stopReason: calls.length ? "toolUse" : "stop"
})
function stream() {
  const out = createAssistantMessageEventStream()
  ask({ model: true }).then(reply => {
    const said = message(reply)
    out.push({ type: "done", reason: said.stopReason, message: said })
  })
  return out
}
const models = createModels()
models.setProvider({
  id: model.provider, name: model.name, getModels: () => [model], stream, streamSimple: stream,
  auth: { apiKey: { name: "none", resolve: async () => ({ auth: { apiKey: "none" }, source: "Swift" }) } }
})

const tool = ({ name, parameters }) => defineTool({
  // The model gets its tools from Swift. Pi would write them into the file with every request.
  name, label: name, description: "", parameters: {},
  async execute(args, { callId }) {
    // A converted argument can turn a missing target into a real action.
    const valid = validateToolArguments({ name, parameters }, { name, arguments: args })
    if (JSON.stringify(valid) !== JSON.stringify(args)) throw new Error("Other arguments")
    // What came out goes from Swift to the model. The conversation only keeps a line about what was done.
    const { done } = await ask({ tool: callId })
    if (done === undefined) throw new Error("Nothing came of it")
    return { output: [{ type: "text", text: done }] }
  }
})

// What Swift calls. Each ends with an event. Without one, something went wrong.
let harness, root
const work = {
  async open(tools) {
    const registry = createRegistry()
    registry.install(defineExtension({ name: "juju", tools: tools.map(tool) }))
    try {
      harness = await Harness.open(await SqliteStorage.open(database), {
        models, registry, identity: { attribution: null }, setTimer: () => () => {},
        settings: { toolExecution: "sequential", retry: { enabled: false }, compaction: { enabled: false } }
      }, context)
      root = await harness.root(context, { agent: { model: { provider: model.provider, modelId: model.id } } })
      event = { done: true }
    } catch (error) {
      event = { unreadable: true }
      throw error
    }
  },
  async ask({ said, at }) {
    // Nobody wants a request from hours ago carried out.
    await root.abort(context)
    // Swift hands the model what was said before, so Pi only has to read this request.
    await root.reset(undefined, context)
    const request = await root.submit({ type: "input", content: said, entry: { kind: UserEntry.kind, data: { at } } }, context)
    const { status } = await request.wait(context)
    await harness.close(context)
    if (status === "done") event = { done: true }
  },
  async write(turns) {
    await root.commit(async tx => {
      const timestamp = Date.now()
      for (const { said, at, done, answer } of turns) {
        await tx.appendEntry(UserEntry, root.id, { data: { at }, model: [{ role: "user", content: said, timestamp }] })
        for (const text of done) await tx.appendEntry(ToolResultEntry, root.id, {
          model: [{ role: "toolResult", toolCallId: "", toolName: "", content: [{ type: "text", text }], isError: false, timestamp }]
        })
        if (answer !== null) await tx.appendEntry(AssistantEntry, root.id, { model: [message({ calls: [], answer })] })
      }
    }, context)
    await harness.close(context)
    event = { done: true }
  }
}
for (const [name, start] of Object.entries(work)) {
  globalThis[name] = json => { event = undefined; start(JSON.parse(json)).catch(error => failed(`${error} ${error?.stack}`)) }
}
globalThis.go = json => { event = undefined; resume(JSON.parse(json)) }
globalThis.read = () => JSON.stringify(event)
