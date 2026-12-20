import secrets
import string
import functions_framework
from google.cloud import secretmanager

@functions_framework.cloud_event
def rotate_secret(cloud_event):
    attributes = cloud_event.data.get("message", {}).get("attributes", {})
    event_type = attributes.get("eventType")
    secret_name = attributes.get("secretId")

    if event_type != "SECRET_ROTATE" or not secret_name:
        print(f"Skipping eventType={event_type}, secretId={secret_name}")
        return

    client = secretmanager.SecretManagerServiceClient()
    alphabet = string.ascii_letters + string.digits + "!@#$%^&*"
    new_password = "".join(secrets.choice(alphabet) for _ in range(24))

    response = client.add_secret_version (
        request={
            "parent": secret_name
            "payload": {"data": new_password.encode("UTF-8")}
        }
    )
    print (f"Rotated secret successfully: {response.name}")
    