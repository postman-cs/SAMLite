# SAMLite - Easy Service Account Authentication for Postman

A simple tool that lets you create Postman service accounts without enabling username/password login for your whole team.

## What Does This Do?

Postman normally requires you to enable username/password authentication to create service accounts. This is a security risk because it means anyone on your team could bypass SSO and log in with just a password.

**SAMLite solves this** by running a temporary, local SAML login system that only works for your specific service account. You run it, authenticate the service account, get your API keys, and shut it down. No security compromises.

## Requirements

Before you start, make sure you have:

- **A Mac** (with Homebrew installed)
- **Node.js** installed on your computer
- **Admin access** to your Postman team settings

Don't have these? Here's how to get them:
- Homebrew: Open Terminal and paste: `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"`
- Node.js: `brew install node`

## How to Use It

### Step 1: Run the Script

Open Terminal, navigate to this folder, and run:

```bash
./run.sh
```

The script will automatically install any missing tools.

### Step 2: Follow the Prompts

The script will ask you for some information. Here's where to find each piece:

1. **Service account email** - The email address you want to use for the service account (you'll need to invite this email to your team first)

2. **ACS URL** - Found in Postman:
   - Go to your team settings
   - Click "Authentication"
   - Click "Add Authentication Method"
   - Select "SAML 2.0"
   - Copy the "ACS URL" shown on this page

3. **Entity ID** - On the same Postman SAML configuration page, copy the "Entity ID"

4. **Encryption Certificate** (optional) - If Postman provides a certificate file, download it and place it in this folder as `cert.pem`

### Step 3: Upload the Metadata File

After entering your information, the script will create a file called `idp-metadata.xml`.

Go back to the Postman SAML configuration page and upload this file where it asks for "Identity Provider Metadata".

Click "Continue" or "Save".

### Step 4: Note the Access Code

When the script finishes setting up, it will display a big **ACCESS CODE** in your terminal (something like `A1B2C3D4`). 

Keep this terminal window visible - you'll need this code in the next step.

### Step 5: Authenticate

1. Go to your Postman team's login page (your-team.postman.co)
2. Select the new SAML authentication option
3. You'll see a page asking for an "Access Code" - enter the code from your terminal
4. Click "Continue to SAML Login"
5. On the SAML page, just click "Sign In"
6. You're now logged in as the service account!

### Step 6: Get Your API Keys

Once authenticated, you can create API keys for the service account from the Postman settings.

### Step 7: Clean Up

**Important!** When you're done:

1. Press `Ctrl+C` in Terminal to stop the script
2. Go back to Postman Team Settings > Authentication
3. Remove the SAML provider you created

This ensures nobody else can use this temporary login method.

## Saved Configuration

The script remembers your email, ACS URL, and Entity ID. Next time you run it, it will ask if you want to use your saved configuration - just press Enter to skip re-entering those values.

**However**, you'll still need to re-upload the `idp-metadata.xml` file to Postman each time you run the script. This is because the Cloudflare tunnel URL changes every time, and that URL is embedded in the metadata file.

### Authentication fails in Postman

- Make sure the service account email was invited to your Postman team
- Double-check that you copied the ACS URL and Entity ID correctly
- Make sure you uploaded the `idp-metadata.xml` file to Postman

### The script won't start

Make sure nothing else is using port 7000. You can check by running:
```bash
lsof -i :7000
```

If something is using it, either stop that process or run the script and enter a different port number when asked.

## Security Notes

- **Access code protection**: The SAML login page requires an access code that's only shown in your terminal. This prevents random people who find the tunnel URL from authenticating.
- Only run this tool when you need to authenticate a service account
- Always remove the SAML provider from Postman when you're done
- The script automatically cleans up when you stop it
- A new access code is generated each time you run the script

## Need Help?

If you run into issues:
1. Try stopping the script (`Ctrl+C`) and running it again
2. Delete any generated files (`idp.crt`, `idp.key`, `config.js`, `idp-metadata.xml`) and start fresh
3. Make sure you have the latest version of this tool
