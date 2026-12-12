import requests
from msal import ConfidentialClientApplication
import json
import os

# Set these as environment variables before running - never hardcode secrets.

tenant_id = os.environ["AZURE_TENANT_ID"]
client_id = os.environ["AZURE_CLIENT_ID"]
client_secret = os.environ["AZURE_CLIENT_SECRET"]
sharepoint_site_url = os.environ["SHAREPOINT_SITE_URL"]  # e.g. https://contoso.sharepoint.com/sites/MySite/
authority = f"https://login.microsoftonline.com/{tenant_id}"
scope = ["https://graph.microsoft.com/.default"]
print("🔑 Requesting access token...")
app = ConfidentialClientApplication(
   client_id=client_id,
   authority=authority,
   client_credential=client_secret
)
token_response = app.acquire_token_for_client(scopes=scope)
if "access_token" not in token_response:
   print("❌ Failed to acquire token. Check your client credentials.")
   print(json.dumps(token_response, indent=2))
   raise SystemExit
access_token = token_response["access_token"]
print("✅ Token successfully acquired.")
site_path = sharepoint_site_url.replace("https://", "").replace("/", ":")
endpoint = f"https://graph.microsoft.com/v1.0/sites/{site_path}"
headers = {"Authorization": f"Bearer {access_token}"}
print(f"🌐 Testing access to: {sharepoint_site_url}")
response = requests.get(endpoint, headers=headers)
if response.status_code == 200:
   print("✅ Successfully connected to SharePoint site via SPN!")
   site_info = response.json()
   print(json.dumps(site_info, indent=2))
elif response.status_code == 401:
   print("❌ 401 Unauthorized - Token valid, but SharePoint permissions missing.")
else:
   print(f"❌ Connection failed. Status code: {response.status_code}")
   print(response.text)
try:
   print("\n📋 Checking all available sites (if permitted)...")
   list_response = requests.get("https://graph.microsoft.com/v1.0/sites", headers=headers)
   if list_response.status_code == 200:
       print("✅ Site listing successful!")
       print(json.dumps(list_response.json(), indent=2))
   else:
       print(f"ℹ️ Listing sites returned {list_response.status_code}: likely limited access.")
except Exception as e:
   print("⚠️ Error while listing sites:", str(e))