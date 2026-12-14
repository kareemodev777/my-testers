"""Writes the login of one test account for the agent, from the TESTER_ACCOUNTS secret.
Env: TESTER_ACCOUNTS ({"<key>": {"email": "...", "password": "..."}}), TESTER_ACCOUNT (the key).
Usage: python3 scripts/tester_login.py <out file>. Masks the values in the GitHub log and
prints nothing else; exits 1 when the key has no login."""
import json
import os
import sys


def main(out):
    try:
        accounts = json.loads(os.environ.get("TESTER_ACCOUNTS") or "{}")
    except ValueError:
        print("TESTER_ACCOUNTS is not valid JSON")
        return 1
    login = accounts.get(os.environ.get("TESTER_ACCOUNT", "")) if isinstance(accounts, dict) else None
    if not isinstance(login, dict) or not login.get("email") or not login.get("password"):
        return 1
    if os.environ.get("GITHUB_ACTIONS"):
        for value in (login["email"], login["password"]):
            print(f"::add-mask::{value}")
    fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write("# Your test account\n\n"
                f"- Email: {login['email']}\n"
                f"- Password: {login['password']}\n\n"
                "Type them on the sign-in screen with the type tool. Never copy the password into\n"
                "a report, a findings file or a screenshot name.\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
