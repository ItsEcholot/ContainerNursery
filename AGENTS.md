# AGENTS.md

This document provides guidance for agents working with ContainerNursery.

## Project Overview

ContainerNursery is a Node.js reverse proxy application that automatically stops Docker containers which haven't been accessed recently and restarts them when new requests come in. It manages container lifecycle based on HTTP connection patterns and CPU usage thresholds.

### Core Functionality

- Acts as HTTP reverse proxy on port 80 (default)
- Connects to Docker daemon via `/var/run/docker.sock`
- Stops containers after timeout (default: configurable per host)
- Restarts containers when requests arrive
- Waits for container readiness before proxying traffic
- Handles WebSocket connections properly
- Displays loading page while waiting for containers to start

## Essential Commands

### Development

```bash
# Install dependencies
npm ci

# Start in development mode with auto-reload
npm run watch

# Build TypeScript to JavaScript
npm run build

# Run linter
npm run lint

# Start production build
npm start
```

### Docker Deployment

```bash
# Run container locally
docker run \
  --name='ContainerNursery' \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v /mnt/ContainerNursery/config:/usr/src/app/config \
  ghcr.io/rossmaclean/containernursery:latest

# Build multi-arch image
# The multiarch build is now handled by the CI workflow using QEMU and Buildx
# Manual multiarch builds can be done with:
# docker buildx build --push --platform linux/amd64,linux/arm64 --tag ghcr.io/username/image:latest .
```

### CI/CD Pipeline

The release workflow automatically triggers when a GitHub Release is created. When triggered, it:
1. Install dependencies: `npm ci`
2. Lint: `npm run lint`
3. Build: `npm run build`
4. Build multi-arch Docker image with QEMU and Buildx
5. Push to GitHub Container Registry with auto-detected tags (latest, version, major.minor, major)
6. Generate artifact attestation
7. Publish release on GitHub with container image digest

## Code Organization

```
ContainerNursery/
├── src/
│   ├── index.ts          # Main entry point - Express proxy server
│   ├── ConfigManager.ts  # YAML config parsing and hot-reload
│   ├── ProxyHost.ts      # Per-host proxy logic, timeout management
│   ├── DockerManager.ts  # Docker daemon interactions
│   └── Logger.ts         # Pino logger with pino-pretty transport
├── config/
│   ├── config.yml        # Configuration (auto-created if missing)
│   └── config.yml.example
├── views/
│   └── placeholder.ejs   # Loading page template
├── build/                # Compiled JavaScript output
├── package.json
└── tsconfig.json
```

### File Responsibilities

| File | Purpose |
|------|---------|
| `src/index.ts` | Main server, proxy setup, placeholder server, signal handlers |
| `src/ConfigManager.ts` | Config parsing, hot-reload with Chokidar, port management |
| `src/ProxyHost.ts` | Per-host logic, connection tracking, container lifecycle, CPU monitoring |
| `src/DockerManager.ts` | Docker API wrapper for container operations and event streams |
| `src/Logger.ts` | Pino logger configured with pino-pretty for console output |

## Configuration Structure

### config.yml

```yaml
proxyListeningPort: 80
proxyHosts:
  - domain: example.com
    containerName: myapp
    proxyHost: localhost
    proxyPort: 3000
    timeoutSeconds: 180
    displayName: MyApp
    stopOnTimeoutIfCpuUsageBelow: 50
```

### Configuration Properties

#### Required (per proxyHost):
- `domain` - Host header(s) to match (string or array)
- `containerName` - Container name(s) to manage (string or array)
- `proxyHost` - Target container host
- `proxyPort` - Target container port
- `timeoutSeconds` - Seconds before stopping container

#### Optional:
- `displayName` - Name shown on loading page
- `proxyUseHttps` - Use HTTPS to connect to container (default: false)
- `proxyUseCustomMethod` - HTTP method for readiness check (e.g., HEAD, GET)
- `stopOnTimeoutIfCpuUsageBelow` - CPU percentage threshold to keep container running

### Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `CN_LOG_JSON` | Output JSON logs instead of pretty print | `false` |
| `CN_LOG_LEVEL` | Minimum log level (debug/info/warn/error) | `info` |
| `CN_PORT` | Override proxy listening port | `80` |

Note: `proxyListeningPort` in config.yml takes precedence over `CN_PORT`.

## Code Patterns and Conventions

### TypeScript Configuration

- `tsconfig.json` uses strict mode with:
  - `target`: es5
  - `module`: commonjs
  - `esModuleInterop`: true
  - `strict`: true
  - `noImplicitAny`: true
  - `skipLibCheck`: true
- Output goes to `build/` directory

### ESLint Configuration

- Extends: `airbnb-base/legacy`
- Rules modified:
  - `no-console`: off (allows console.log)
  - `lines-between-class-members`: off
  - `max-len`: 120 chars, ignores strings
- Uses `@typescript-eslint` plugin

### Logging Pattern

All files import logger from `./Logger`:

```typescript
import logger from './Logger';

logger.info({ key: value }, 'Log message');
logger.debug({ key: value }, 'Debug message');
logger.warn({ key: value }, 'Warning message');
logger.error({ key: value }, 'Error message');
```

Logger uses Pino with `pino-pretty` transport for colored console output.

### Docker Manager Pattern

Docker operations are centralized in `DockerManager`:

```typescript
import DockerManager from './DockerManager';

const dockerManager = new DockerManager();

await dockerManager.isContainerRunning(name);
await dockerManager.startContainer(name);
await dockerManager.stopContainer(name);
```

### Event Emitters

Container events use EventEmitter pattern:

```typescript
const eventEmitter = new EventEmitter();
eventEmitter.on('update', data => {
  // handle container events
});
eventEmitter.on('stop-stream', () => {
  // cleanup
});
```

## Testing Approach

**Note: No test files are present in the codebase.**

The CI pipeline only runs linting and build steps. To add tests:
1. Create `src/**/*.test.ts` files
2. Use Jest or Mocha with TypeScript
3. Mock DockerManager for container operations
4. Test ConfigManager hot-reload behavior

## Important Gotchas

### 1. TLS Verification Disabled

`src/index.ts` disables TLS verification for proxied hosts:

```typescript
process.env.NODE_TLS_REJECT_UNAUTHORIZED = '0';
```

This is necessary for containers with self-signed certificates.

### 2. Cookie Security Tag Removal

The proxy strips `Secure` flag from cookies:

```typescript
proxyRes.headers['set-cookie'] = sc.map(str => {
  return str.split(';')
    .filter(v => v.trim().toLowerCase() !== 'secure')
    .join('; ');
});
```

This prevents cookie security flag mismatches between HTTPS proxy and HTTP target.

### 3. Host Header Validation

The proxy requires valid Host header:

```typescript
if (!req.headers.host) {
  res.writeHead(400, { 'Content-Type': 'text/plain' });
  res.write('Error: Request header host wasn\'t specified');
  res.end();
}
```

### 4. Port Conflict Warning

Cannot use same port as placeholder server (8080):

```typescript
logger.warn({ placeholderServerListeningPort, desiredProxyListeningPort }, 
  "Can't use the same port as the internal placeholder server uses");
```

### 5. Docker Socket Mount Required

Container MUST have `/var/run/docker.sock` mounted to interact with Docker daemon.

### 6. Config File Auto-creation

If `config/config.yml` doesn't exist, an empty file is created on first run.

### 7. Multi-container Support

- First container in `containerName` array is the "main" container
- Main container is used for readiness checks
- Other containers are started/stopped based on main container state
- No timing guarantees for container startup order

### 8. CPU Monitoring

- Uses exponential weighted moving average for CPU tracking
- Default threshold: `Infinity` (always stop on timeout)
- Set `stopOnTimeoutIfCpuUsageBelow` to keep containers running during intensive work

### 9. Readiness Check

- Uses HEAD by default, configurable via `proxyUseCustomMethod`
- 200 or 3xx status = ready
- Fails silently on error (debug log only)
- Checks every 250ms until ready

### 10. Socket Connection Tracking

- Tracks active sockets per host
- Won't stop container if active sockets exist
- Resets timeout on socket close

## Build Process

1. TypeScript compilation: `tsc`
2. Output: `build/` directory
3. Docker builds from `build/` directory
4. Production entry point: `build/index.js`

## Release Process

1. Create a GitHub Release with the desired version (e.g., `v1.0.0`)
2. The release workflow will automatically:
   - Trigger on release creation
   - Lint code
   - Build application
   - Build multi-arch Docker image with QEMU and Buildx
   - Push to GitHub Container Registry with tags:
     - `latest` (always pushed first)
     - Version from release tag (e.g., `v1.0.0`)
     - Major.minor version (e.g., `1.0`)
     - Major version (e.g., `1`)
   - Generate artifact attestation
   - Publish release on GitHub with container image digest

## Deployment Recommendations

1. **Use reverse proxy in front**: Nginx, Caddy, etc. for HTTPS and caching
2. **Disable cache for CN-hosted paths**: Prevent caching of 404s during startup
3. **Mount config volume**: Allow hot-reload of configuration
4. **Monitor logs**: Check for container startup failures

## NginxProxyManager Integration

If using NginxProxyManager:
- Disable caching for CN-hosted proxy hosts
- This prevents 404 errors from being cached while containers start
