/**
 * Simple authentication proxy for saml-idp
 * Requires a password before allowing access to the SAML IdP
 */

const http = require('http');
const crypto = require('crypto');

const PROXY_PORT = process.env.PROXY_PORT || 7000;
const IDP_PORT = process.env.IDP_PORT || 7001;
const PASSWORD = process.env.AUTH_PASSWORD;

if (!PASSWORD) {
  console.error('AUTH_PASSWORD environment variable is required');
  process.exit(1);
}

// Simple session storage (in-memory)
const validSessions = new Set();

// Generate a session token
function generateSession() {
  return crypto.randomBytes(32).toString('hex');
}

// Parse cookies from request
function parseCookies(req) {
  const cookies = {};
  const cookieHeader = req.headers.cookie;
  if (cookieHeader) {
    cookieHeader.split(';').forEach(cookie => {
      const parts = cookie.split('=');
      cookies[parts[0].trim()] = parts[1]?.trim();
    });
  }
  return cookies;
}

// Parse form data from POST body
function parseBody(req) {
  return new Promise((resolve) => {
    let body = '';
    req.on('data', chunk => body += chunk);
    req.on('end', () => {
      const params = new URLSearchParams(body);
      resolve(Object.fromEntries(params));
    });
  });
}

// Login page HTML
const loginPage = `
<!DOCTYPE html>
<html>
<head>
  <title>SAMLite - Authentication Required</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
      background: linear-gradient(135deg, #1a1a2e 0%, #16213e 100%);
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
      color: #fff;
    }
    .container {
      background: rgba(255,255,255,0.1);
      padding: 40px;
      border-radius: 16px;
      backdrop-filter: blur(10px);
      border: 1px solid rgba(255,255,255,0.2);
      width: 100%;
      max-width: 400px;
    }
    h1 { margin-bottom: 8px; font-size: 24px; }
    p { color: rgba(255,255,255,0.7); margin-bottom: 24px; font-size: 14px; }
    .error { color: #ff6b6b; margin-bottom: 16px; padding: 12px; background: rgba(255,107,107,0.1); border-radius: 8px; }
    label { display: block; margin-bottom: 8px; font-size: 14px; color: rgba(255,255,255,0.9); }
    input[type="password"] {
      width: 100%;
      padding: 12px 16px;
      border: 1px solid rgba(255,255,255,0.3);
      border-radius: 8px;
      background: rgba(255,255,255,0.1);
      color: #fff;
      font-size: 16px;
      margin-bottom: 20px;
    }
    input[type="password"]:focus { outline: none; border-color: #4dabf7; }
    button {
      width: 100%;
      padding: 14px;
      background: #4dabf7;
      color: #fff;
      border: none;
      border-radius: 8px;
      font-size: 16px;
      font-weight: 600;
      cursor: pointer;
      transition: background 0.2s;
    }
    button:hover { background: #339af0; }
  </style>
</head>
<body>
  <div class="container">
    <h1>SAMLite</h1>
    <p>Enter the access code shown in your terminal to continue.</p>
    {{ERROR}}
    <form method="POST" action="/__auth">
      <label for="password">Access Code</label>
      <input type="password" id="password" name="password" placeholder="Enter access code" autofocus required>
      <button type="submit">Continue to SAML Login</button>
    </form>
  </div>
</body>
</html>
`;

// Proxy request to saml-idp
function proxyRequest(req, res) {
  const options = {
    hostname: '127.0.0.1',
    port: IDP_PORT,
    path: req.url,
    method: req.method,
    headers: { ...req.headers, host: `127.0.0.1:${IDP_PORT}` }
  };

  const proxyReq = http.request(options, proxyRes => {
    res.writeHead(proxyRes.statusCode, proxyRes.headers);
    proxyRes.pipe(res);
  });

  proxyReq.on('error', err => {
    console.error('Proxy error:', err.message);
    res.writeHead(502);
    res.end('Bad Gateway - SAML IdP not responding');
  });

  req.pipe(proxyReq);
}

// Main server
const server = http.createServer(async (req, res) => {
  const cookies = parseCookies(req);
  const sessionId = cookies['samlite_session'];
  const isAuthenticated = sessionId && validSessions.has(sessionId);

  // Handle auth form submission
  if (req.url === '/__auth' && req.method === 'POST') {
    const body = await parseBody(req);
    if (body.password === PASSWORD) {
      const session = generateSession();
      validSessions.add(session);
      res.writeHead(302, {
        'Set-Cookie': `samlite_session=${session}; Path=/; HttpOnly`,
        'Location': '/'
      });
      res.end();
    } else {
      res.writeHead(200, { 'Content-Type': 'text/html' });
      res.end(loginPage.replace('{{ERROR}}', '<div class="error">Invalid access code. Check your terminal for the correct code.</div>'));
    }
    return;
  }

  // If not authenticated, show login page
  if (!isAuthenticated) {
    res.writeHead(200, { 'Content-Type': 'text/html' });
    res.end(loginPage.replace('{{ERROR}}', ''));
    return;
  }

  // Proxy to saml-idp
  proxyRequest(req, res);
});

server.listen(PROXY_PORT, '127.0.0.1', () => {
  console.log(`Auth proxy listening on http://127.0.0.1:${PROXY_PORT}`);
  console.log(`Proxying to SAML IdP on port ${IDP_PORT}`);
});

