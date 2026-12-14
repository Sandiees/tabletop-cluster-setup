import json
import urllib.request
import urllib.error
from getpass import getpass

# Grafana is running on the Raspberry Pi 5
GRAFANA_URL = "http://localhost:3000"


def check_connection():
    """Check that the Grafana HTTP API is available."""

    url = f"{GRAFANA_URL}/api/health"

    try:
        with urllib.request.urlopen(url, timeout=5) as response:
            data = json.load(response)

        print("Grafana connection successful!")
        print(f"Database status: {data.get('database')}")
        print(f"Version: {data.get('version')}")

    except urllib.error.URLError as error:
        print(f"Connection failed: {error}")


def main():
    check_connection()


if __name__ == "__main__":
    main()
