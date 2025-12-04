# Local SAML IdP for Postman Service Account

Complete all-in-one solution for authenticating Postman service accounts via local SAML 2.0 without enabling username/password.

## Problem

Postman requires username/password authentication to be enabled to create service accounts. This is a security risk, even temporarily - any user could potentially log in with credentials instead of using SSO.

## Solution

Run a local SAML Identity Provider that authenticates only your specific service account. Uses Cloudflare Tunnel to expose it securely to Postman.

## Quick Start

```bash
./run.sh
```

That's it. The script will:
1. Install `cloudflared` and `saml-idp` (if needed)
2. Ask for configuration (email, ACS URL, audience)
3. Generate certificates and SAML metadata
4. Start a Cloudflare Tunnel
5. Generate the IdP metadata XML file
6. Start the SAML IdP server

## Prerequisites

- macOS with Homebrew (or manually install `cloudflared` and `saml-idp`)
- Node.js (for `saml-idp`)

## Workflow

1. Run `./run.sh`
2. Provide configuration when prompted:
   - Service account email
   - SAML ACS URL (from Postman admin > Authentication > SAML 2.0)
   - SAML Audience/Entity ID (from Postman)
3. The script generates and displays `idp-metadata.xml` path
4. Upload `idp-metadata.xml` to Postman SAML configuration
5. The SAML IdP server stays running - authenticate your service account in Postman
6. Extract API keys from authenticated session
7. Stop with Ctrl+C

## Generated Files

| File | Purpose |
|------|---------|
| `idp.crt` | Signing certificate |
| `idp.key` | Signing key (keep secure) |
| `idp-metadata.xml` | Upload to Postman SAML config |
| `config.js` | User configuration (auto-generated) |
| `.run-config` | Runtime settings (internal) |

## Configuration Prompts

- **Service account email**: The email address for this SAML user (e.g., `api-user@postman.com`)
- **SAML ACS URL**: From Postman admin settings (usually `https://identity.getpostman.com/saml/acs`)
- **SAML Audience**: From Postman admin settings (usually `https://identity.getpostman.com`)
- **First/Last name**: Optional, defaults to "Service Account"
- **Local port**: Defaults to 7000

## Troubleshooting

### "Cloudflare Tunnel failed to start"
- Check `cloudflared` is installed: `which cloudflared`
- Try installing manually: `brew install cloudflare/cloudflare/cloudflared`
- Check for port conflicts on 7000

### "saml-idp not found"
- Check Node.js is installed: `node --version`
- Install globally: `npm install -g saml-idp`

### "Signature verification failed in Postman"
- Ensure you uploaded the correct `idp-metadata.xml` file
- Run the script again to regenerate with correct configuration

### "ACS URL mismatch"
- Check the ACS URL from Postman matches what you provided
- Rerun `./run.sh` with correct values

## Security Notes

- This IdP auto-authenticates without verifying credentials (it's local-only)
- Only run when actively authenticating the service account
- The tunnel is exposed publicly - use Cloudflare Access controls if needed
- Keep `idp.key` secure
- Delete generated files after extracting API keys

## Advanced: Multiple Service Accounts

To set up additional service accounts, simply run `./run.sh` again with different email addresses. Each generates its own configuration.

## Cleanup

When done:
1. Stop the script (Ctrl+C)
2. Delete the Cloudflare Tunnel session
3. Remove the SAML provider from Postman admin
4. Delete this directory

## Support

For issues with:
- **cloudflared**: https://developers.cloudflare.com/cloudflare-one/
- **saml-idp**: https://github.com/aredo/saml-idp
- **Postman SAML**: Check Postman admin documentation
