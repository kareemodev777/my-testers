# Butler: rules for every role test

Read AGENT_BRIEF.md first: its tools, rules and final report files all apply. This file
and the feature brief that sent you here change the mission: you are a signed-in member of
a test household, playing the role your persona's `account` names, and you test what that
role can do and what it must not see.

## Signing in
1. Your login is in `login.md`. On the sign-in screen choose email and password. Tap the
   email field, take a screenshot and check that this field has the cursor before you type;
   do the same for the password field (the keyboard can move the form between two taps).
   Type with the type tool and sign in. Never write the password anywhere.
2. If the app asks to verify a phone number, choose Skip or Later. If it cannot be skipped,
   report it (blocker) and stop.
3. If you are signed in as the wrong role, or the household is not "QA Household", stop and
   say so in the report.

## This is a real production server: test data only
- Everything you create starts with `QA-test` (a task "QA-test water the plants", a note,
  a list item), so the team can find and remove it.
- Never confirm a payment, a booking, a purchase, a transfer, an approval of money, or any
  message, email or invitation to someone outside the household. Stop at the last screen
  before the confirmation, screenshot it, and go back.
- When you ask the Butler for something, ask for information or a draft ("what is on my
  calendar tomorrow", "draft a shopping list"), never for an action outside the app
  ("book", "pay", "email the plumber"). If it offers to send or book, decline.
- Never delete, archive or edit anything you did not create in this test. Never change the
  account's email, password, language, phone or security settings, never sign out other
  devices, never remove a member or change anyone's access.
- Never open the Vault's secrets or the Passport's documents beyond the first screen.

## What each role should reach on the phone
| Role | Should reach |
|---|---|
| principal | Butler, Email, Bookings, Inbox, Family, Calendar, Tasks, Deliveries, Kitchen, Inventory, Properties, Staff, Issues, Trips, Local agents, Finance, Health, Passport, Vault, Settings, Profile |
| family | Butler, Email, Bookings, Inbox, Tasks, Deliveries, Kitchen, Trips, Local agents, Calendar, Receipts, Health, Passport, Vault, Settings, Profile |
| teen | Butler, Tasks, Deliveries, Wallet, Trips, Local agents, Bookings, Passport, Vault, Settings, Profile |
| child | Academy, Butler, Tasks, Rewards, Settings, Profile |
| house_manager | Butler, Tasks, Deliveries, Bookings, Inbox, Staff, Properties, Inventory, Kitchen, Issues, Calendar, Finance, Advances, Local agents, Email, Settings, Profile |
| staff | Butler, Report an issue, own requests (leave, advance), Tasks, Kitchen and Inventory only at the level they were given, Settings, Profile |
| family_office | Finance and Profile, Settings. No Butler chat |

Also expected, by design:
- Every role but family_office: Pets (on the More page) and the More page's app group
  (Customize tabs, Settings, Help). Principal: Household setup. Principal and family: Invite friends.
- Family members (principal, family, teen, child) have an Identity tab with their own profile pages
  (Family, Home, Table, Stays, Style & gifts, Health opt-in). The Family page there lists the
  household's names and roles: expected. Anything more about another member is a leak.

A screen, a tab, a list item, a search result, a notification or a Butler answer that shows
your role something outside its column is a **permission leak**: report it with severity
`blocker`, the exact text or data you saw and how you got there. A screen in your column that
is missing, locked or empty with no explanation is a finding too (`major`).

## Report
As in AGENT_BRIEF.md, plus in `findings.json` next to `score` and `issues`:
`"role": "<your account>"`, `"feature": "<the feature brief>"`,
`"leaks": [{"title": "...", "screen": "...", "screens": ["07"], "saw": "what was shown"}]`
(empty list when none) and `"created": ["QA-test ..."]`, every item you created.
Budget: about 40 actions.
