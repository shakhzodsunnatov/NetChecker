#!/usr/bin/env node
// NetChecker MCP Bridge
// Forwards MCP tool calls → NetChecker HTTP server on device
// Zero dependencies — pure Node.js built-ins
//
// Auto-discovery: tries localhost:9876 first (simulator/iproxy),
// then NETCHECKER_URL env var (real device Wi-Fi IP).
// NETCHECKER_TOKEN: the token from MCPConfiguration, if the app sets one.

const http = require('http');
const { randomUUID } = require('crypto');

const URLS = [...new Set(['http://localhost:9876', process.env.NETCHECKER_URL].filter(Boolean))];
const TOKEN = process.env.NETCHECKER_TOKEN;

// The address that answered last time is tried first
let lastURL = URLS[0];

// ─── MCP Protocol over stdio ──────────────────────────────────────────────────

process.stdin.setEncoding('utf8');
let buffer = '';

process.stdin.on('data', (chunk) => {
    buffer += chunk;
    const lines = buffer.split('\n');
    buffer = lines.pop() || '';
    for (const line of lines) {
        if (line.trim()) {
            try { handleMessage(JSON.parse(line)); } catch (_) {}
        }
    }
});

async function handleMessage(msg) {
    const { id, method, params } = msg;

    switch (method) {
        case 'initialize':
            respond(id, {
                protocolVersion: '2024-11-05',
                capabilities: { tools: {} },
                serverInfo: { name: 'netchecker', version: '1.0.0' }
            });
            break;

        case 'notifications/initialized':
            break; // no response needed

        case 'tools/list':
            respond(id, { tools: TOOLS });
            break;

        case 'tools/call':
            await handleToolCall(id, params);
            break;

        default:
            if (id !== undefined) respond(id, null);
    }
}

// ─── Tool Definitions ─────────────────────────────────────────────────────────

const TOOLS = [
    {
        name: 'netchecker_log',
        description: 'Send a structured log entry to NetChecker on the iOS/macOS device. Use this to track API calls, file operations, code changes, test runs, and other AI tool actions.',
        inputSchema: {
            type: 'object',
            properties: {
                operationType: {
                    type: 'string',
                    enum: ['apiCall', 'fileRead', 'fileWrite', 'fileDelete',
                           'codeGeneration', 'codeRefactor', 'codeFix',
                           'testExecution', 'testAssertion',
                           'buildStart', 'buildComplete', 'buildError',
                           'commandExecution', 'schemaValidation', 'custom'],
                    description: 'Type of operation'
                },
                url: { type: 'string', description: 'URL (for apiCall operations)' },
                method: { type: 'string', description: 'HTTP method (GET, POST, etc.)' },
                statusCode: { type: 'number', description: 'HTTP response status code' },
                expectedStatusCode: { type: 'number', description: 'Expected status code for validation' },
                expectedFields: {
                    type: 'array',
                    items: { type: 'string' },
                    description: 'Expected JSON fields in response body'
                },
                severity: {
                    type: 'string',
                    enum: ['debug', 'info', 'warning', 'error', 'critical'],
                    default: 'info'
                },
                sessionId: { type: 'string', description: 'Session identifier' },
                flowId: { type: 'string', description: 'Flow ID to group related operations' },
                sequenceNumber: { type: 'number', description: 'Order within the flow' },
                tags: { type: 'array', items: { type: 'string' } },
                description: { type: 'string', description: 'Human-readable description of the operation' }
            },
            required: ['operationType']
        }
    },
    {
        name: 'netchecker_flow_start',
        description: 'Start a named flow in NetChecker to group a set of related operations (e.g. "Implementing login feature"). Call this at the beginning of a task.',
        inputSchema: {
            type: 'object',
            properties: {
                flowId: { type: 'string', description: 'Unique flow identifier' },
                flowName: { type: 'string', description: 'Human-readable flow name' },
                flowDescription: { type: 'string', description: 'What this flow implements' },
                sessionId: { type: 'string' }
            },
            required: ['flowId', 'flowName']
        }
    },
    {
        name: 'netchecker_flow_end',
        description: 'End a flow in NetChecker. Call this when the task is complete. The app will show the full timeline and offer to generate Swift tests.',
        inputSchema: {
            type: 'object',
            properties: {
                flowId: { type: 'string' },
                status: { type: 'string', enum: ['completed', 'failed'], default: 'completed' }
            },
            required: ['flowId']
        }
    },
    {
        name: 'netchecker_status',
        description: 'Check if NetChecker MCP server is running on the device',
        inputSchema: { type: 'object', properties: {} }
    },
    {
        name: 'netchecker_list',
        description: 'Get the list of recorded HTTP requests and AI tool operations from NetChecker. Use this to review what API calls were made, check for errors, or understand what the app has been doing.',
        inputSchema: {
            type: 'object',
            properties: {
                limit: { type: 'number', description: 'Max records to return (default 50, max 200)' },
                filter: {
                    type: 'string',
                    enum: ['all', 'mcp', 'errors'],
                    description: 'all = everything, mcp = only AI tool logs, errors = only failed requests',
                    default: 'all'
                }
            }
        }
    },
    {
        name: 'netchecker_get_record',
        description: 'Get full details of a single request by its ID (including request/response headers and body)',
        inputSchema: {
            type: 'object',
            properties: {
                recordId: { type: 'string', description: 'Record ID from netchecker_list' }
            },
            required: ['recordId']
        }
    },
    {
        name: 'netchecker_clear',
        description: 'Clear all recorded traffic from NetChecker. Use before starting a new test session.',
        inputSchema: { type: 'object', properties: {} }
    },
    {
        name: 'netchecker_execute',
        description: 'Execute an HTTP request THROUGH the iOS/macOS device. The device makes the request using its own network stack (with real auth tokens, cookies, certificates). Returns the full response. Use this to test APIs without needing to authenticate — the app already has the session.',
        inputSchema: {
            type: 'object',
            properties: {
                url: { type: 'string', description: 'Full URL to request' },
                method: { type: 'string', description: 'HTTP method (GET, POST, PUT, DELETE)', default: 'GET' },
                headers: {
                    type: 'object',
                    description: 'Additional HTTP headers',
                    additionalProperties: { type: 'string' }
                },
                body: { type: 'string', description: 'Request body (for POST/PUT)' },
                timeoutSeconds: { type: 'number', description: 'Timeout in seconds (default 30)' }
            },
            required: ['url']
        }
    },
    {
        name: 'netchecker_triggers',
        description: 'List all available triggers (app actions) that AI can invoke remotely. Triggers are registered by the app developer to expose specific actions like "refresh data", "navigate to screen", "start login flow", etc.',
        inputSchema: { type: 'object', properties: {} }
    },
    {
        name: 'netchecker_trigger',
        description: 'Invoke a registered trigger (app action) by its tag. Use netchecker_triggers to see available triggers first. This lets AI remotely control the app: navigate screens, trigger API calls, refresh data, test flows.',
        inputSchema: {
            type: 'object',
            properties: {
                tag: { type: 'string', description: 'Trigger tag from netchecker_triggers' },
                params: {
                    type: 'object',
                    description: 'Parameters for the trigger',
                    additionalProperties: { type: 'string' }
                }
            },
            required: ['tag']
        }
    }
];

// ─── Tool Handlers ────────────────────────────────────────────────────────────

async function handleToolCall(id, params) {
    const { name, arguments: args } = params;

    try {
        let result;

        if (name === 'netchecker_log') {
            const body = {
                id: randomUUID(),
                timestamp: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z'),
                operationType: args.operationType,
                source: { toolName: 'claude-code', sessionId: args.sessionId || 'claude-code-session' },
                severity: args.severity || 'info',
                tags: args.tags || []
            };

            if (args.flowId) {
                body.flowContext = {
                    flowId: args.flowId,
                    sequenceNumber: args.sequenceNumber ?? 0
                };
            }

            // Build payload — Swift expects { type, data: { ...fields } }
            if (args.url) {
                body.payload = {
                    type: 'networkCall',
                    data: {
                        url: args.url,
                        method: args.method || 'GET',
                        ...(args.statusCode !== undefined && { statusCode: args.statusCode })
                    }
                };
            } else {
                body.payload = {
                    type: 'raw',
                    data: args.description || args.operationType
                };
            }

            // Add expectations if provided
            if (args.expectedStatusCode || args.expectedFields) {
                body.expectations = {};
                if (args.expectedStatusCode) body.expectations.expectedStatusCode = args.expectedStatusCode;
                if (args.expectedFields) body.expectations.expectedFields = args.expectedFields;
            }

            result = await send('POST', `/log`, body);

        } else if (name === 'netchecker_flow_start') {
            result = await send('POST', `/flow/start`, {
                flowId: args.flowId,
                flowName: args.flowName,
                ...(args.flowDescription && { flowDescription: args.flowDescription }),
                source: { toolName: 'claude-code', sessionId: args.sessionId || 'claude-code-session' }
            });

        } else if (name === 'netchecker_flow_end') {
            result = await send('POST', `/flow/end`, {
                flowId: args.flowId,
                status: args.status || 'completed'
            });

        } else if (name === 'netchecker_status') {
            result = await send('GET', `/status`);

        } else if (name === 'netchecker_list') {
            const limit = args.limit || 50;
            const filter = args.filter || 'all';
            result = await send('GET', `/records?limit=${encodeURIComponent(limit)}&filter=${encodeURIComponent(filter)}`);

        } else if (name === 'netchecker_get_record') {
            result = await send('GET', `/records/${encodeURIComponent(args.recordId)}`);

        } else if (name === 'netchecker_clear') {
            result = await send('DELETE', `/records`);

        } else if (name === 'netchecker_execute') {
            result = await send('POST', `/execute`, {
                url: args.url,
                method: args.method || 'GET',
                headers: args.headers || {},
                body: args.body,
                timeoutSeconds: args.timeoutSeconds || 30
            }, ((args.timeoutSeconds || 30) + 5) * 1000);

        } else if (name === 'netchecker_triggers') {
            result = await send('GET', `/triggers`);

        } else if (name === 'netchecker_trigger') {
            result = await send('POST', `/trigger`, {
                tag: args.tag,
                params: args.params || {}
            }, 30000);

        } else {
            throw new Error(`Unknown tool: ${name}`);
        }

        respond(id, {
            content: [{ type: 'text', text: JSON.stringify(result, null, 2) }]
        });

    } catch (err) {
        respond(id, {
            content: [{ type: 'text', text: err.message }],
            isError: true
        });
    }
}

// ─── HTTP Helpers ─────────────────────────────────────────────────────────────

const CONNECT_TIMEOUT = 3000;

// Tries each address once. A request that reached the app is never sent again:
// /execute and /trigger must not run twice.
async function send(method, path, body, timeout = 10000) {
    const urls = [lastURL, ...URLS.filter(url => url !== lastURL)];
    for (const url of urls) {
        try {
            const result = await request(method, url + path, body, timeout);
            lastURL = url;
            return result;
        } catch (err) {
            if (err.reachedApp) throw err;
        }
    }
    throw new Error(`NetChecker unreachable at ${URLS.join(', ')}.\nMake sure the app is running and MCP server is started.`);
}

function request(method, url, body, timeout) {
    return new Promise((resolve, reject) => {
        const data = body === undefined ? undefined : JSON.stringify(body);
        const headers = {};
        if (data !== undefined) {
            headers['Content-Type'] = 'application/json';
            headers['Content-Length'] = Buffer.byteLength(data);
        }
        if (TOKEN) headers.Authorization = `Bearer ${TOKEN}`;

        let reachedApp = false;
        const fail = (message) => reject(Object.assign(new Error(message), { reachedApp }));

        const req = http.request(url, { method, headers, agent: false }, (res) => {
            let out = '';
            res.setEncoding('utf8');
            res.on('data', chunk => out += chunk);
            res.on('error', err => fail(err.message));
            res.on('end', () => {
                let json;
                try { json = JSON.parse(out); } catch { json = { raw: out }; }
                if (res.statusCode >= 400) fail(json.error || `HTTP ${res.statusCode}`);
                else resolve(json);
            });
        });

        let timer = setTimeout(() => req.destroy(new Error('Connection timed out')), CONNECT_TIMEOUT);
        req.on('socket', socket => socket.once('connect', () => {
            reachedApp = true;
            clearTimeout(timer);
            timer = setTimeout(() => req.destroy(new Error(`No answer in ${timeout / 1000} s`)), timeout);
        }));
        req.on('error', err => fail(err.message));
        req.on('close', () => clearTimeout(timer));
        req.end(data);
    });
}

function respond(id, result) {
    process.stdout.write(JSON.stringify({ jsonrpc: '2.0', id, result }) + '\n');
}
