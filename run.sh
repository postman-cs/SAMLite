#!/bin/bash
#
# All-in-One Local SAML IdP for Postman Service Account
#
# This script:
#   1. Installs cloudflared (if needed)
#   2. Installs saml-idp (if needed)
#   3. Takes all configuration inputs
#   4. Generates certificates
#   5. Sets up Cloudflare Tunnel
#   6. Generates SAML metadata
#   7. Starts the IdP
#   8. Cleans up automatically on Ctrl+C
#
# Usage: ./run.sh
#

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Global variables for cleanup
TUNNEL_PID=""
TUNNEL_OUTPUT=""
SAML_PID=""
PROXY_PID=""
ENCRYPTION_PUBKEY=""
ACCESS_CODE=""

# Cleanup function - runs on Ctrl+C
cleanup() {
    echo ""
    echo -e "${YELLOW}⏹ Shutting down...${NC}"

    # Kill auth proxy if running
    if [[ ! -z "$PROXY_PID" ]] && kill -0 $PROXY_PID 2>/dev/null; then
        kill $PROXY_PID 2>/dev/null || true
    fi

    # Kill SAML IdP if running
    if [[ ! -z "$SAML_PID" ]] && kill -0 $SAML_PID 2>/dev/null; then
        kill $SAML_PID 2>/dev/null || true
    fi

    # Kill Cloudflare Tunnel if running
    if [[ ! -z "$TUNNEL_PID" ]] && kill -0 $TUNNEL_PID 2>/dev/null; then
        print_info "Closing Cloudflare Tunnel..."
        kill $TUNNEL_PID 2>/dev/null || true
        sleep 1
    fi

    # Clean up temp files
    if [[ ! -z "$TUNNEL_OUTPUT" ]] && [[ -f "$TUNNEL_OUTPUT" ]]; then
        rm -f "$TUNNEL_OUTPUT"
    fi
    
    if [[ ! -z "$ENCRYPTION_PUBKEY" ]] && [[ -f "$ENCRYPTION_PUBKEY" ]]; then
        rm -f "$ENCRYPTION_PUBKEY"
    fi

    # Remove .run-config
    if [[ -f "$SCRIPT_DIR/.run-config" ]]; then
        rm -f "$SCRIPT_DIR/.run-config"
    fi

    echo ""
    echo -e "${GREEN}✓ Cleanup complete${NC}"
    echo -e "${YELLOW}To run again: ./run.sh${NC}"
    echo ""
    exit 0
}

# Set trap for Ctrl+C
trap cleanup SIGINT

print_header() {
    echo ""
    echo -e "${BLUE}╔════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║  Postman SAML IdP - All-in-One Setup${NC}"
    echo -e "${BLUE}╚════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

print_step() {
    echo -e "${GREEN}▶ $1${NC}"
}

print_info() {
    echo -e "${YELLOW}ℹ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

# Function to save config incrementally
save_config() {
    local email_val="${EMAIL:-}"
    local acs_url_val="${ACS_URL:-}"
    local audience_val="${AUDIENCE:-}"
    local first_name_val="${FIRST_NAME:-Service}"
    local last_name_val="${LAST_NAME:-Account}"
    local port_val="${PORT:-7000}"
    
    # Load existing values if config file exists
    if [[ -f "$CONFIG_FILE" ]]; then
        if [[ -z "$email_val" ]]; then
            email_val=$(grep -o '"email": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
        fi
        if [[ -z "$acs_url_val" ]]; then
            acs_url_val=$(grep -o '"acs_url": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
        fi
        if [[ -z "$audience_val" ]]; then
            audience_val=$(grep -o '"audience": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
        fi
        if [[ "$first_name_val" == "Service" ]]; then
            first_name_val=$(grep -o '"first_name": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
            first_name_val="${first_name_val:-Service}"
        fi
        if [[ "$last_name_val" == "Account" ]]; then
            last_name_val=$(grep -o '"last_name": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
            last_name_val="${last_name_val:-Account}"
        fi
        if [[ "$port_val" == "7000" ]]; then
            port_val=$(grep -o '"port": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
            port_val="${port_val:-7000}"
        fi
    fi
    
    # Escape values for JSON
    email_val=$(echo "$email_val" | sed 's/"/\\"/g')
    acs_url_val=$(echo "$acs_url_val" | sed 's/"/\\"/g')
    audience_val=$(echo "$audience_val" | sed 's/"/\\"/g')
    first_name_val=$(echo "$first_name_val" | sed 's/"/\\"/g')
    last_name_val=$(echo "$last_name_val" | sed 's/"/\\"/g')
    
    cat > "$CONFIG_FILE" << EOFCONFIG
{
  "email": "$email_val",
  "acs_url": "$acs_url_val",
  "audience": "$audience_val",
  "first_name": "$first_name_val",
  "last_name": "$last_name_val",
  "port": "$port_val"
}
EOFCONFIG
}

# Check prerequisites
print_header
print_step "Checking prerequisites..."

# Install cloudflared if needed
if ! command -v cloudflared &> /dev/null; then
    print_info "cloudflared not found. Installing..."
    if [[ "$OSTYPE" == "darwin"* ]]; then
        brew install cloudflare/cloudflare/cloudflared 2>/dev/null || {
            print_error "Failed to install cloudflared. Please install manually:"
            echo "  brew install cloudflare/cloudflare/cloudflared"
            exit 1
        }
    else
        print_error "Please install cloudflared manually: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/install-and-setup/installation/"
        exit 1
    fi
fi

# Install saml-idp if needed
if ! command -v saml-idp &> /dev/null; then
    print_info "saml-idp not found. Installing..."
    npm install -g saml-idp 2>/dev/null || {
        print_error "Failed to install saml-idp. Please install manually:"
        echo "  npm install -g saml-idp"
        exit 1
    }
fi

print_step "Prerequisites OK"
echo ""

# Get configuration
CONFIG_FILE="$SCRIPT_DIR/saved-config.json"

echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}"
echo -e "${BLUE}Configuration${NC}"
echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}"
echo ""

# Check if saved config exists
if [[ -f "$CONFIG_FILE" ]]; then
    # Load saved config
    SAVED_EMAIL=$(grep -o '"email": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
    SAVED_ACS_URL=$(grep -o '"acs_url": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
    SAVED_AUDIENCE=$(grep -o '"audience": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
    SAVED_FIRST_NAME=$(grep -o '"first_name": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
    SAVED_LAST_NAME=$(grep -o '"last_name": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
    SAVED_PORT=$(grep -o '"port": *"[^"]*"' "$CONFIG_FILE" | cut -d'"' -f4)
    
    print_info "Found saved configuration:"
    echo "  Email:     $SAVED_EMAIL"
    echo "  ACS URL:   $SAVED_ACS_URL"
    echo "  Entity ID: $SAVED_AUDIENCE"
    echo "  Name:      $SAVED_FIRST_NAME $SAVED_LAST_NAME"
    echo "  Port:      $SAVED_PORT"
    echo ""
    read -p "Use saved configuration? [Y/n]: " USE_SAVED
    
    if [[ ! "$USE_SAVED" =~ ^[Nn]$ ]]; then
        EMAIL="$SAVED_EMAIL"
        ACS_URL="$SAVED_ACS_URL"
        AUDIENCE="$SAVED_AUDIENCE"
        FIRST_NAME="$SAVED_FIRST_NAME"
        LAST_NAME="$SAVED_LAST_NAME"
        PORT="$SAVED_PORT"
        print_step "Using saved configuration"
        echo ""
    else
        # Fall through to prompt for new values
        rm -f "$CONFIG_FILE"
    fi
fi

# Prompt for values if not loaded from saved config
if [[ -z "$EMAIL" ]]; then
    echo -e "${YELLOW}Before continuing, please:${NC}"
    echo "  1. Invite the service account email to your Postman team"
    echo "  2. Go to Postman Team Settings > Authentication"
    echo "  3. Click 'Add Authentication Method'"
    echo "  4. Select 'SAML 2.0'"
    echo "  5. You'll need the ACS URL and Entity ID from the Postman SAML configuration page"
    echo "  6. (Optional) Download Postman's encryption certificate (cert.pem) and place it in this directory"
    echo ""
    read -p "Press Enter when you're ready to continue..."
    echo ""

    read -p "Service account email (must have been invited to the team): " EMAIL
    if [[ -z "$EMAIL" ]]; then
        print_error "Email is required"
        exit 1
    fi
    save_config

    read -p "SAML ACS URL (from Postman SAML 2.0 configuration): " ACS_URL
    if [[ -z "$ACS_URL" ]]; then
        print_error "ACS URL is required"
        exit 1
    fi
    save_config

    read -p "SAML Entity ID (from Postman SAML 2.0 configuration): " AUDIENCE
    if [[ -z "$AUDIENCE" ]]; then
        print_error "Entity ID is required"
        exit 1
    fi
    save_config

    read -p "First name [Service]: " FIRST_NAME
    FIRST_NAME="${FIRST_NAME:-Service}"
    save_config

    read -p "Last name [Account]: " LAST_NAME
    LAST_NAME="${LAST_NAME:-Account}"
    save_config

    read -p "Local port [7000]: " PORT
    PORT="${PORT:-7000}"
    save_config
fi

# Handle encryption certificate separately (not saved)
echo ""
echo -e "${YELLOW}Encryption Certificate (Optional):${NC}"
echo "  Postman provides an encryption certificate (usually saved as cert.pem)."
echo "  Place cert.pem in this directory, or provide the path to the certificate file."
if [[ -f "$SCRIPT_DIR/cert.pem" ]]; then
    print_info "Found cert.pem in current directory"
    ENCRYPTION_CERT="$SCRIPT_DIR/cert.pem"
    read -p "Use cert.pem from current directory? [Y/n]: " USE_CERT
    if [[ "$USE_CERT" =~ ^[Nn]$ ]]; then
        read -p "Path to Postman encryption certificate [Press Enter to skip]: " ENCRYPTION_CERT
        ENCRYPTION_CERT="${ENCRYPTION_CERT:-}"
    fi
else
    read -p "Path to Postman encryption certificate (cert.pem) [Press Enter to skip]: " ENCRYPTION_CERT
    ENCRYPTION_CERT="${ENCRYPTION_CERT:-}"
fi

echo ""
print_step "Configuration received"
echo ""

# Generate unique issuer (using HTTPS URL format for Postman compatibility)
# Use md5 on macOS, md5sum on Linux
if command -v md5 &> /dev/null; then
    ISSUER="https://local-saml-idp-$(echo -n "$EMAIL" | md5 | cut -c1-8).local"
else
    ISSUER="https://local-saml-idp-$(echo -n "$EMAIL" | md5sum | cut -c1-8).local"
fi

# Generate certificate
print_step "Generating signing certificate..."
openssl req -new -x509 -days 365 -nodes \
    -out "$SCRIPT_DIR/idp.crt" \
    -keyout "$SCRIPT_DIR/idp.key" \
    -subj "/CN=local-saml-idp/O=Local IdP/emailAddress=$EMAIL" \
    2>/dev/null
CERT_BASE64=$(cat "$SCRIPT_DIR/idp.crt" | grep -v "BEGIN\|END" | tr -d '\n')

# Generate config.js
print_step "Generating user configuration..."
# Escape single quotes in variables for JavaScript
EMAIL_ESC=$(echo "$EMAIL" | sed "s/'/\\\'/g")
FIRST_NAME_ESC=$(echo "$FIRST_NAME" | sed "s/'/\\\'/g")
LAST_NAME_ESC=$(echo "$LAST_NAME" | sed "s/'/\\\'/g")
cat > "$SCRIPT_DIR/config.js" << EOF
/**
 * User Profile for SAML IdP
 */
module.exports = {
  user: {
    userName: '$EMAIL_ESC',
    nameIdFormat: 'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress',
    email: '$EMAIL_ESC',
    firstName: '$FIRST_NAME_ESC',
    lastName: '$LAST_NAME_ESC'
  },
  metadata: [
    {
      id: 'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress',
      optional: false,
      displayName: 'Email Address',
      description: 'The email address of the user'
    },
    {
      id: 'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name',
      optional: true,
      displayName: 'Full Name',
      description: 'The full name of the user'
    },
    {
      id: 'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/givenname',
      optional: true,
      displayName: 'First Name',
      description: 'The first name of the user'
    },
    {
      id: 'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/surname',
      optional: true,
      displayName: 'Last Name',
      description: 'The last name of the user'
    }
  ],
  claim: {
    'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress': '$EMAIL_ESC',
    'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name': '$FIRST_NAME_ESC $LAST_NAME_ESC',
    'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/givenname': '$FIRST_NAME_ESC',
    'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/surname': '$LAST_NAME_ESC'
  }
};
EOF

# ============================================
# STEP 1: Start SAML IdP and Auth Proxy
# ============================================
# Generate access code for authentication
ACCESS_CODE=$(openssl rand -hex 4 | tr '[:lower:]' '[:upper:]')

# Internal port for SAML IdP (proxy listens on external port)
IDP_PORT=$((PORT + 1))

echo ""
print_step "Starting SAML IdP..."

# Check if encryption certificate is provided and valid
if [[ ! -z "$ENCRYPTION_CERT" ]]; then
    if [[ -f "$ENCRYPTION_CERT" ]]; then
        print_info "Using encryption certificate: $ENCRYPTION_CERT"
        # Extract public key from certificate for encryption
        ENCRYPTION_PUBKEY=$(mktemp)
        openssl x509 -pubkey -noout -in "$ENCRYPTION_CERT" > "$ENCRYPTION_PUBKEY" 2>/dev/null
        if [[ $? -ne 0 ]] || [[ ! -s "$ENCRYPTION_PUBKEY" ]]; then
            print_error "Failed to extract public key from encryption certificate"
            print_info "Continuing without encryption..."
            rm -f "$ENCRYPTION_PUBKEY"
            saml-idp \
                --host "127.0.0.1" \
                --port "$IDP_PORT" \
                --issuer "$ISSUER" \
                --acsUrl "$ACS_URL" \
                --audience "$AUDIENCE" \
                --cert "$SCRIPT_DIR/idp.crt" \
                --key "$SCRIPT_DIR/idp.key" \
                --configFile "$SCRIPT_DIR/config.js" &
            SAML_PID=$!
        else
            saml-idp \
                --host "127.0.0.1" \
                --port "$IDP_PORT" \
                --issuer "$ISSUER" \
                --acsUrl "$ACS_URL" \
                --audience "$AUDIENCE" \
                --cert "$SCRIPT_DIR/idp.crt" \
                --key "$SCRIPT_DIR/idp.key" \
                --configFile "$SCRIPT_DIR/config.js" \
                --encryptAssertion \
                --encryptionCert "$ENCRYPTION_CERT" \
                --encryptionPublicKey "$ENCRYPTION_PUBKEY" &
            SAML_PID=$!
        fi
    else
        print_error "Encryption certificate file not found: $ENCRYPTION_CERT"
        print_info "Continuing without encryption..."
        saml-idp \
            --host "127.0.0.1" \
            --port "$IDP_PORT" \
            --issuer "$ISSUER" \
            --acsUrl "$ACS_URL" \
            --audience "$AUDIENCE" \
            --cert "$SCRIPT_DIR/idp.crt" \
            --key "$SCRIPT_DIR/idp.key" \
            --configFile "$SCRIPT_DIR/config.js" &
        SAML_PID=$!
    fi
else
    saml-idp \
        --host "127.0.0.1" \
        --port "$IDP_PORT" \
        --issuer "$ISSUER" \
        --acsUrl "$ACS_URL" \
        --audience "$AUDIENCE" \
        --cert "$SCRIPT_DIR/idp.crt" \
        --key "$SCRIPT_DIR/idp.key" \
        --configFile "$SCRIPT_DIR/config.js" &
    SAML_PID=$!
fi

# Wait for SAML IdP to start
print_info "Waiting for SAML IdP to start..."
for i in {1..30}; do
    if curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:$IDP_PORT" 2>/dev/null | grep -q "200\|302\|404"; then
        break
    fi
    if ! kill -0 $SAML_PID 2>/dev/null; then
        print_error "SAML IdP process died during startup"
        exit 1
    fi
    sleep 1
done

# Verify SAML IdP is running
if ! kill -0 $SAML_PID 2>/dev/null; then
    print_error "SAML IdP failed to start"
    exit 1
fi

print_info "SAML IdP is running (PID: $SAML_PID)"

# Start authentication proxy
print_step "Starting authentication proxy on port $PORT..."
AUTH_PASSWORD="$ACCESS_CODE" PROXY_PORT="$PORT" IDP_PORT="$IDP_PORT" node "$SCRIPT_DIR/auth-proxy.js" > /dev/null 2>&1 &
PROXY_PID=$!

# Wait for proxy to start
sleep 2
if ! kill -0 $PROXY_PID 2>/dev/null; then
    print_error "Auth proxy failed to start"
    kill $SAML_PID 2>/dev/null || true
    exit 1
fi

print_info "Auth proxy is running (PID: $PROXY_PID)"
echo ""

# ============================================
# STEP 2: Start Cloudflare Tunnel
# ============================================
# Now that saml-idp is running, cloudflared can verify the origin

print_step "Starting Cloudflare Tunnel..."
echo -e "${YELLOW}⏳ This will start a tunnel. Detecting public URL...${NC}"
echo ""

# Start tunnel in background and capture output
# Use 127.0.0.1 instead of localhost for more reliable binding
TUNNEL_OUTPUT=$(mktemp)
cloudflared tunnel --url http://127.0.0.1:$PORT > "$TUNNEL_OUTPUT" 2>&1 &
TUNNEL_PID=$!

# Wait for tunnel to be ready and extract URL
TUNNEL_URL=""
print_info "Waiting for tunnel to initialize..."
for i in {1..60}; do
    # Check if tunnel process is still running
    if ! kill -0 $TUNNEL_PID 2>/dev/null; then
        print_error "Cloudflare Tunnel process died"
        cat "$TUNNEL_OUTPUT"
        rm -f "$TUNNEL_OUTPUT"
        kill $SAML_PID 2>/dev/null || true
        exit 1
    fi
    
    # Check for tunnel URL in output
    if grep -q "https://" "$TUNNEL_OUTPUT" 2>/dev/null; then
        TUNNEL_URL=$(grep -oP 'https://[a-z0-9-]+\.trycloudflare\.com' "$TUNNEL_OUTPUT" | head -1)
        if [[ ! -z "$TUNNEL_URL" ]]; then
            # Extract hostname from URL
            TUNNEL_HOST=$(echo "$TUNNEL_URL" | sed 's|https://||')
            
            # Force DNS resolution
            print_info "Tunnel URL detected: $TUNNEL_URL"
            print_info "Forcing DNS resolution..."
            
            # Use dig to force DNS lookup (if available)
            if command -v dig &> /dev/null; then
                dig +short "$TUNNEL_HOST" > /dev/null 2>&1
            fi
            
            # Also try host command
            if command -v host &> /dev/null; then
                host "$TUNNEL_HOST" > /dev/null 2>&1
            fi
            
            # Wait for edge propagation and verify tunnel is accessible
            print_info "Verifying tunnel is accessible (wait a second)..."
            for attempt in {1..10}; do
                if curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$TUNNEL_URL" 2>/dev/null | grep -q "200\|302"; then
                    print_info "Tunnel verified accessible"
                    break
                fi
                if [[ $attempt -eq 10 ]]; then
                    print_info "Tunnel may take a moment to fully propagate"
                fi
                sleep 2
            done
            
            # Verify tunnel is still running
            if ! kill -0 $TUNNEL_PID 2>/dev/null; then
                print_error "Cloudflare Tunnel died after initialization"
                cat "$TUNNEL_OUTPUT"
                rm -f "$TUNNEL_OUTPUT"
                kill $SAML_PID 2>/dev/null || true
                exit 1
            fi
            break
        fi
    fi
    sleep 1
done

if [[ -z "$TUNNEL_URL" ]]; then
    print_error "Failed to start Cloudflare Tunnel (timeout after 60 seconds)"
    print_error "Tunnel output:"
    cat "$TUNNEL_OUTPUT"
    kill $TUNNEL_PID 2>/dev/null || true
    kill $SAML_PID 2>/dev/null || true
    rm -f "$TUNNEL_OUTPUT"
    exit 1
fi

print_info "Tunnel URL: $TUNNEL_URL"
print_info "Tunnel is running (PID: $TUNNEL_PID)"
echo ""

# Generate metadata with actual tunnel URL
print_step "Generating SAML metadata..."
cat > "$SCRIPT_DIR/idp-metadata.xml" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<EntityDescriptor xmlns="urn:oasis:names:tc:SAML:2.0:metadata"
                  entityID="$ISSUER">
  <IDPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol"
                    WantAuthnRequestsSigned="false">
    <KeyDescriptor use="signing">
      <KeyInfo xmlns="http://www.w3.org/2000/09/xmldsig#">
        <X509Data>
          <X509Certificate>$CERT_BASE64</X509Certificate>
        </X509Data>
      </KeyInfo>
    </KeyDescriptor>
    <NameIDFormat>urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress</NameIDFormat>
    <NameIDFormat>urn:oasis:names:tc:SAML:2.0:nameid-format:persistent</NameIDFormat>
    <SingleSignOnService Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect"
                         Location="$TUNNEL_URL/saml/sso"/>
    <SingleSignOnService Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST"
                         Location="$TUNNEL_URL/saml/sso"/>
  </IDPSSODescriptor>
</EntityDescriptor>
EOF

echo ""
echo -e "${GREEN}╔════════════════════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║  Setup Complete - Ready for Postman Configuration${NC}"
echo -e "${GREEN}╚════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${YELLOW}Upload this file to Postman:${NC}"
echo "  $SCRIPT_DIR/idp-metadata.xml"
echo ""
echo -e "${YELLOW}Configuration:${NC}"
echo "  Email:           $EMAIL"
echo "  Name:            $FIRST_NAME $LAST_NAME"
echo "  Issuer:          $ISSUER"
echo "  ACS URL:         $ACS_URL"
echo "  Entity ID:        $AUDIENCE"
echo "  Local Port:      $PORT"
echo "  Tunnel URL:      $TUNNEL_URL"
echo ""
echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}"
echo ""
# Both services are now running
echo ""
echo -e "${GREEN}✓ Everything is running!${NC}"
echo ""
echo -e "${RED}╔════════════════════════════════════════════════════════╗${NC}"
echo -e "${RED}║                    ACCESS CODE                         ║${NC}"
echo -e "${RED}║                                                        ║${NC}"
echo -e "${RED}║                      ${NC}${GREEN}$ACCESS_CODE${NC}${RED}                        ║${NC}"
echo -e "${RED}║                                                        ║${NC}"
echo -e "${RED}║  Enter this code when visiting the tunnel URL          ║${NC}"
echo -e "${RED}╚════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}"
echo -e "${YELLOW}Next Steps:${NC}"
echo ""
echo "  1. Upload idp-metadata.xml to Postman:"
echo "     - Go to Postman Team Settings > Authentication > SAML 2.0"
echo "     - Upload the file: $SCRIPT_DIR/idp-metadata.xml"
echo "     - Click 'Continue' or 'Save'"
echo ""
echo "  2. Go to your postman subdomain and select the new SAML provider"
echo ""
echo "  3. Enter the access code ($ACCESS_CODE) when prompted"
echo ""
echo "  4. Click 'Sign In' on the SAML page to authenticate"
echo ""
echo "  5. Press Ctrl+C when done to stop and clean up"
echo ""
echo "  6. Remember to remove the SAML provider from Postman when done"
echo ""
echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}"
echo ""

# Wait for SAML process (cleanup trap will handle it)
wait $SAML_PID 2>/dev/null || true
