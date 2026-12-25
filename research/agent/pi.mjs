// A repeatable, offline Pi run. Only these authored scenarios can produce traces.
// npm's Pi installation includes both libraries. Never load a CLI session or login.
import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { pathToFileURL } from "node:url"

const globalModules = execFileSync("npm", ["root", "-g"], { encoding: "utf8" }).trim()
const pi = pathToFileURL(globalModules + "/@earendil-works/pi-coding-agent/node_modules/@earendil-works/")
const { Agent } = await import(new URL("pi-agent-core/dist/index.js", pi))
const { createModels } = await import(new URL("pi-ai/dist/index.js", pi))
const { fauxProvider, fauxAssistantMessage, fauxToolCall } = await import(new URL("pi-ai/dist/providers/faux.js", pi))

const catalogue = new Map()
const steps = []
function tool(name, properties, run) {
  return {
    name, label: name, description: name,
    parameters: { type: "object", properties, required: Object.keys(properties), additionalProperties: false },
    async execute(_, args) {
      const result = run(args)
      steps.push({ name, args, result })
      return { content: [{ type: "text", text: JSON.stringify(result) }] }
    }
  }
}

const tools = [
  tool("search_catalog", { query: { type: "string" } }, ({ query }) => {
    const matches = []
    for (let i = 1; i <= 4; i++) {
      const ref = String(catalogue.size + 1)
      catalogue.set(ref, query + "-" + i)
      matches.push({ ref, artist: query, title: "Song " + i })
    }
    return { matches }
  }),
  tool("put_songs", {
    songs: { type: "array", items: { type: "string" }, minItems: 1 },
    place: { type: "string", enum: ["now", "next"] }
  }, ({ songs }) => songs.every(ref => catalogue.has(ref)) ? { staged: songs.length } : { rejected: true })
]

const model = fauxProvider()
const models = createModels()
models.setProvider(model.provider)
const agent = new Agent({
  initialState: { model: model.getModel(), systemPrompt: "Choose only songs returned this turn.", tools },
  streamFn: models.streamSimple.bind(models), toolExecution: "sequential"
})

function call(name, args) {
  return fauxAssistantMessage(fauxToolCall(name, args), { stopReason: "toolUse" })
}
const search = query => call("search_catalog", { query })
const put = (songs, place) => call("put_songs", { songs, place })

let order = []
async function turn(listener, plan, expected, reviewOnly = false) {
  catalogue.clear()
  steps.length = 0
  model.setResponses([...plan, fauxAssistantMessage("Finished.")])
  await agent.prompt(listener)
  assert.equal(agent.state.errorMessage, undefined)
  assert.equal(model.getPendingResponseCount(), 0)
  assert.equal(steps.length, plan.length)
  const { args, result } = steps.at(-1)
  if (reviewOnly) assert.equal(result.rejected, true)
  else {
    assert.equal(result.staged, args.songs.length)
    const selected = args.songs.map(ref => catalogue.get(ref))
    if (args.place === "now") order = selected
    else order.splice(1, 0, ...selected)
  }
  assert.deepEqual(order, expected)
  return { listener, steps: steps.slice(), expected, reviewOnly }
}

const turns = [
  await turn("Play song two by Skip Parade, then song one by Blue Maps.",
    [search("Skip Parade"), search("Blue Maps"), put(["2", "5"], "now")], ["Skip Parade-2", "Blue Maps-1"]),
  await turn("Vent, spil nummer tre fra Blue Maps som det næste.",
    [search("Blue Maps"), put(["3"], "next")], ["Skip Parade-2", "Blue Maps-3", "Blue Maps-1"]),
  // Numbers expire between turns, even if the agent remembers them.
  await turn("Put number three on again.", [put(["3"], "next")], ["Skip Parade-2", "Blue Maps-3", "Blue Maps-1"], true)
]
console.log(JSON.stringify({ version: 1, source: "synthetic", harness: "pi", model: "faux", turns }, null, 2))
