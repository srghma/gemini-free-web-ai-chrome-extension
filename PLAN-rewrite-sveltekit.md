I have extension that watches what ai responds eg. in aistudio.google.com and in chatgpt.com , kind of multiplexer, user will be able to talk with both pages through web app, extension <-websocket-> lean server <-rest-> sveltekit app

migrate backend/Server to use
[[require]]
name = "lean-tea"
git = "https://github.com/Verilean/lean-tea"
rev = "main"

the extension from extension/src before was talking using websockets to server frontend/src/cli.ts, this server should be removed and replaced with our lean rewrite backend/Server, the only thing that should be left from
frontend/src/ is sveltekit-written-frontend, but it should become a static web app


on just dev: 1. build static web app into frontend-build (for example, or maybe it should be frontend/.svelte-kit/output/client?), 2. build lean server app backend/Server, the backend/Server should serve files of sveltekit
static webapp. sveltekit static webapp should talk with lean backend using rest api, while extension using websockets

ask me questions to create a
