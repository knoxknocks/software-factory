# <project name>

One or two lines: what this project is and who uses it.

The factory's agents read this file first. Keep it short and exact: every line
should save an agent from guessing. Replace every `<...>`, and delete any section
that doesn't apply.

## Architecture

The big decisions live in `design/architecture.md`; read it before adding a function,
a table, a queue or any AWS resource. In short:

- Backend: AWS serverless. API Gateway or a Lambda function URL in front, Python
  3.12 Lambda functions, SQS between steps, DynamoDB for state, S3 for files,
  Secrets Manager for secrets. Infra is CDK (Python) in `backend/infra/`.
- Frontend: React + TypeScript, built with Vite, served as static files.
- Agents (if any): Strands agents on Amazon Bedrock AgentCore Runtime, with
  AgentCore Gateway, Memory, Identity and Evaluations, and Bedrock Guardrails. See
  Agentic AI applications below.
- A new AWS service, a new table or queue, or a new third-party API is a decision
  for a person: say so in the spec's Boundaries under Escalate.

## Layout

```
backend/
  <function-name>/          one folder per Lambda function, named after the function
    lambda_function.py      the handler: parse the event, call common/, return
    common/                 this function's own modules
      config.py             Config: every environment variable, read once
      models.py             pynamodb models
      <service>.py          one module per outside service (HTTP API, LLM, ...)
    requirements.txt        this function's runtime dependencies, pinned
  tests/
    conftest.py             shared fixtures: Lambda context, HTTP mocking
    requirements.txt        test-only dependencies
    <function-name>/
      test_<function_name>.py
  infra/                    CDK app: app.py, stacks/<resource>_stack.py, stacks/config.py
agents/
  <agent-name>/             one folder per agent, deployed to its own AgentCore Runtime
    agent.py                the entrypoint: build the Strands agent, handle one invocation
    prompts.py              the system prompt and any prompt templates
    tools/                  this agent's own tools, one module per area
      <area>.py             @tool functions: call an outside API or a local Lambda
    config.py               Config: every environment variable, read once
    requirements.txt        runtime dependencies, pinned
    evals/                  AgentCore Evaluations: datasets and evaluator settings
  tests/
    <agent-name>/
      test_tools.py         tools as plain functions
      test_agent.py         the agent with a stubbed model
  bff/                      optional backend-for-frontend: signs calls to AgentCore with SigV4
frontend/                   React + TypeScript + Vite
  src/
    components/             reusable UI pieces
    pages/                  one component per route
    api/                    typed functions that call the backend
design/
  requirements.md           what the system must do (you write it)
  architecture.md           decisions and the reasons behind them (the architect writes it)
  plans/                    the architect's issue plans
```

## Setup

```bash
cd backend && python -m venv .venv && . .venv/bin/activate
pip install -r tests/requirements.txt
for f in */requirements.txt; do pip install -r "$f"; done
cd ../frontend && npm ci
```

## Run locally

- Backend: no local server; run a function through its tests.
- Frontend: `cd frontend && npm run dev -- --port <port>` (Vite). The builder and
  the ux/ui reviewers pass the port the factory gives them.

## Validation

What `factory/checks.sh` runs, so everyone agrees on "passing":

```bash
cd backend && ruff check . && ruff format --check . && pytest -q tests
cd backend/infra && cdk synth --quiet >/dev/null
cd agents && ruff check . && ruff format --check . && pytest -q tests
cd frontend && npm ci --silent && npm run lint && npx tsc --noEmit && npm test -- --run && npm run build
```

Evaluations run separately (see Agentic AI applications): they call a real model
and cost money, so they are not part of `checks.sh`.

## Backend style

- **Handler stays thin.** `lambda_handler(event, context)` validates the event,
  loops over records, calls functions in `common/`, and returns. Business rules live
  in `common/` as plain functions that take arguments and return values, so tests
  can call them without an event.
- **Functions by default.** Use a class only for a pynamodb model, a pydantic
  model, or something that really holds state. Don't keep request data in
  `self.*` and read it from other methods.
- **Typed data, not dicts.** Parse event bodies and outside API responses into
  pydantic models at the edge, and pass those models around. Return a model or a
  small dataclass, never a tuple of more than two values.
- **Config.** `common/config.py` has one `Config` class that reads every
  environment variable once, with types (`float(...)`, `int(...)`) and defaults.
  Nothing else reads `os.environ`. Secrets come from Secrets Manager at cold start
  into `Config`, never from env files in the repo.
- **AWS clients** are created once at module level (`sqs = boto3.client("sqs")`),
  so tests can patch them.
- **DynamoDB only through pynamodb models** in `common/models.py`; no raw boto3
  table calls.
- **Outside services** each get one module in `common/` (`braze.py`, `llm.py`)
  that hides the URL, auth and payload shape behind a function.
- **Logging and tracing.** Use the logger from `common/utils.py` and Powertools
  `Tracer(service="<function-name>")` with `@tracer.capture_lambda_handler` and
  `@tracer.capture_method`. Never log secrets, tokens or full personal data.
- **Time.** Use timezone-aware datetimes (`datetime.now(ZoneInfo("Asia/Singapore"))`),
  never `+ timedelta(hours=8)`.
- **Errors.** Let failures raise, so SQS retries and then dead-letters the message.
  Catch only what you can handle, and log it with the record's id.
- **No dead code.** Delete code instead of commenting it out; git keeps history.
- **Abstraction.** Write it plainly until the third copy. Shared code between
  functions moves to a shared package only when two or more functions need it.

## Backend tests

- pytest, one file per function: `backend/tests/<function-name>/test_<function_name>.py`.
- Group tests in classes by the behaviour they cover (`class TestValidateReceipt:`),
  with names that state the behaviour (`test_spend_below_minimum_rejected`).
- Load the handler the way the existing tests do: put the function's folder on
  `sys.path`, clear `common` and `lambda_function` from `sys.modules`, then
  `importlib.import_module("lambda_function")` inside the fixture.
- Set environment variables in a fixture with `os.environ.setdefault`; set
  `POWERTOOLS_TRACE_DISABLED=true`.
- Use `lambda_context` from `conftest.py` and small helpers such as
  `make_sqs_event(body)` to build events.
- Mock only the edges: outside HTTP with `responses`, AWS clients by patching the
  module-level client, secrets by patching `get_secret`. Test business rules in
  `common/` directly, with real code and no mocks.
- Every bug fix starts with a test that fails.

## Frontend style

- TypeScript strict mode; no `any`.
- Function components and hooks only. One component per file, named like the file
  (`ReceiptList.tsx`).
- Calls to the backend go through `src/api/`, with typed request and response
  types; components never call `fetch` directly.
- Tests use Vitest and React Testing Library, next to the component
  (`ReceiptList.test.tsx`). Test what the user sees, not component internals.

## Agentic AI applications

How agents are built in this repo. `design/architecture.md` says which agents exist,
what each one does, and which tools, memory and connectors it uses.

### Stack

```
frontend (optional)
  → Cognito M2M token (client credentials)   or   BFF (SigV4-signed)
  → AgentCore Runtime: InvokeAgentRuntime
  → agents/<agent-name>/agent.py (Strands)
      → its own tools: outside APIs, local Lambda functions
      → AgentCore Gateway: shared connectors and outside APIs as MCP tools
      → AgentCore Memory: short-term and long-term
  → Bedrock model, with a Bedrock guardrail
```

### Framework and runtime

- Write every agent with Strands Agents. No other agent framework, and no hand-rolled
  model loops.
- Each agent is one folder in `agents/` and one AgentCore Runtime. `agent.py` exposes
  the entrypoint with the AgentCore SDK (`from bedrock_agentcore.runtime import
  BedrockAgentCoreApp`, then `app = BedrockAgentCoreApp()` and `@app.entrypoint`),
  builds the agent, runs one invocation and returns. The SDK passes the payload
  through unchanged, so the entrypoint parses it into a pydantic model before using
  it. Keep it
  thin, like a Lambda handler: prompts in `prompts.py`, tools in `tools/`, settings
  in `config.py`.
- The model, its ID and its settings come from `Config`, never from literals in
  `agent.py`.
- Every invocation carries a session ID (`runtimeSessionId`) from the caller, and the
  agent passes it to Memory. Never invent one inside the agent.

### Inbound: who may call an agent

- Callers without a user (other services, jobs) use a Cognito machine-to-machine
  token (client credentials) checked by the Runtime's JWT authorizer.
- A frontend never holds AWS credentials or an M2M client secret. It calls the BFF
  in `agents/bff/`, which checks the user's session, then calls
  `InvokeAgentRuntime` signed with SigV4 by its own IAM role. The BFF passes the
  user's identity to the agent in the payload; the agent never trusts a user ID it
  didn't get from the BFF or the token.
- Use one or the other per agent, as `design/architecture.md` says. Don't open both.

### Tools

- A tool used by one agent lives in that agent's `tools/`, as a Strands `@tool`
  function with a docstring that tells the model when to use it and what each
  argument means. Arguments and results are pydantic models or simple types, never
  raw dicts.
- A tool that calls a local Lambda function invokes it with the module-level boto3
  Lambda client and parses the response into a model. The Lambda follows Backend
  style.
- A tool that calls an outside API goes through one module per service, like
  `common/<service>.py` in the backend, and gets its credentials from AgentCore
  Identity (below).
- A tool or connector that several agents share, or that wraps a whole outside API,
  goes behind AgentCore Gateway as an MCP target (a Lambda function, an OpenAPI
  spec or a Smithy model). Agents reach it with Strands' `MCPClient`
  (`strands.tools.mcp`) over `streamablehttp_client(<gateway MCP URL>,
  headers={"Authorization": f"Bearer {token}"})`, and pass
  `list_tools_sync()` to the agent inside `with mcp_client:`. Don't copy the same
  tool into several agents.
- Tools that change data or spend money (send, pay, delete) check their inputs
  themselves; never rely on the model to have checked them.

### Memory

- Conversation history within a session uses AgentCore short-term memory, through
  `AgentCoreMemorySessionManager`
  (`bedrock_agentcore.memory.integrations.strands.session_manager`) passed to the
  Strands `Agent` as `session_manager`. Configure it with `AgentCoreMemoryConfig`
  (`...strands.config`): `memory_id` from `Config`, `session_id` from the
  invocation, and `actor_id` set to the user's ID from the token or the BFF. Never
  keep history in the Runtime's process or in a database of our own.
- Facts that last across sessions (preferences, summaries) use AgentCore long-term
  memory, with the strategies `design/architecture.md` names. Read them through
  `retrieval_config` on `AgentCoreMemoryConfig`, one `RetrievalConfig(top_k=...,
  relevance_score=...)` per namespace. Every namespace includes `{actorId}` (for
  example `/preferences/{actorId}/`), so one user's memory never reaches another.
- Never write secrets or tokens to memory.

### Outbound authentication

All outbound credentials come from AgentCore Identity, never from environment
variables, prompts or code. Pick the flow per service, as `design/architecture.md`
says:

| Calling | Flow | How |
|---------|------|-----|
| Our own API Gateway REST endpoints | API key | `@requires_api_key(provider_name=...)`; send the key as the `x-api-key` header |
| An outside API as the application itself | OAuth 2LO (client credentials) | `@requires_access_token(provider_name=..., scopes=[...], auth_flow="M2M")` |
| An outside API as the signed-in user, with their consent | OAuth 3LO (authorization code) | `@requires_access_token(..., auth_flow="USER_FEDERATION", on_auth_url=...)`; the user approves once through the URL passed to `on_auth_url` |
| A downstream API as the user, with the user's own token | On-behalf-of (token exchange) | `@requires_access_token(..., auth_flow="ON_BEHALF_OF_TOKEN_EXCHANGE")`, which exchanges the inbound user token; never forward the user's token unchanged |

The decorators come from `bedrock_agentcore.identity.auth` and inject the key or
token into the decorated function's `api_key` or `access_token` argument. Each
`provider_name` is a credential provider defined in AgentCore Identity (in CDK or
the deployment script), never created from agent code.

- Tokens stay in the tool that uses them: never in the prompt, the model's context,
  memory or logs.

### Guardrails

- Every model call uses a Bedrock guardrail, set on the Strands `BedrockModel` with
  `guardrail_id` and `guardrail_version` from `Config` (a numbered version in prod,
  never `DRAFT`). No agent runs without one.
- What the guardrail blocks (topics, PII, prompt attacks, grounding) is decided in
  `design/architecture.md`, and the guardrail itself is defined in CDK.
- When the guardrail blocks a request, the agent returns its standard refusal
  message; it doesn't retry the same input.

### Evaluations

- Each agent has an evaluation set in `agents/<agent-name>/evals/`: test cases
  (Strands Evals `Case(input=..., expected_output=...)`) and the AgentCore
  evaluators to apply, built with `create_strands_evaluator` from
  `bedrock_agentcore.evaluation`: built-in ones such as `"Builtin.Helpfulness"`, or
  a custom evaluator's ARN, each with a `test_pass_score`.
- Evaluations judge the agent's traces, not only its answer: the evaluation script
  invokes the deployed agent, fetches its spans with `fetch_spans_from_cloudwatch`
  (they take a few minutes to arrive), and runs an `Experiment` over them.
- A change to a prompt, a tool's docstring, the model or the guardrail adds or
  updates evaluation cases, and is run against AgentCore Evaluations before
  release: `<command or CI job>`. A drop in a score is a failing check.

### Observability

- Logs go to CloudWatch through the Powertools logger, with the session ID and
  request ID on every line. Never log prompts or responses in full if they can
  hold personal data; log their IDs and sizes.
- Traces go to X-Ray: enable AgentCore Runtime observability (OpenTelemetry through
  ADOT, which also feeds Evaluations), and
  use the Powertools tracer in the BFF and in Lambda tools, so one request can be
  followed from the frontend through the agent, its tools and the model.
- Each tool call is a span with the tool name, duration and outcome.

### Agent tests

- Tools are tested as plain functions, with outside APIs mocked with `responses`
  and Lambda calls by patching the module-level client, as in Backend tests.
- The agent is tested with a stubbed model that returns fixed tool calls and
  answers, to check the wiring: the right tools are registered, results flow back,
  the session ID reaches memory. Never call a real model in `checks.sh`.
- Model behaviour (does it pick the right tool, refuse the right things) is tested
  with Evaluations, not unit tests.

## Conventions

- Where documents live, and which changes must update them: a new function, environment
  variable or resource updates `design/architecture.md` and this file.
- Never commit `env_variables*` files with real values or any secret.
- <anything else the agents must never do>
