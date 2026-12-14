# Butler: rules for every role test

Read AGENT_BRIEF.md first: its tools, rules and final report files all apply. This file
and the feature brief that sent you here change the mission: you are a signed-in member of
a test household, playing the role your persona's `account` names. You live this role for
real: a busy household in Dubai with a principal, a spouse, a teen, a child, a house manager,
staff, and a family office that runs the family's affairs. The feature brief gives your role
real situations from a normal week. Do them the way that person would, judge whether the app
makes them easy, and check what your role can and must not see.

## Signing in
1. Your login is in `login.md`. On the sign-in screen choose email and password. Tap the
   email field, take a screenshot and check that this field has the cursor before you type;
   do the same for the password field (the keyboard can move the form between two taps).
   Type with the type tool and sign in. Never write the password anywhere.
2. If the app asks to verify a phone number, choose Skip or Later. If it cannot be skipped,
   report it (blocker) and stop.
3. If the Butler or a screen asks first-time setup questions, answer them briefly as your
   persona would and go on: they are part of the real first use, not a dead end. If they
   block you for more than 5 actions, report it (major) and go around them.
4. If you are signed in as the wrong role, or the household is not "QA Household", stop and
   say so in the report.

## This is a real production server: test data only
- Everything you create starts with `QA-test` (a task "QA-test water the plants", a note,
  a list item), so the team can find and remove it.
- Never confirm a payment, a booking, a purchase, a transfer, an approval of money, or any
  message, email or invitation to someone outside the household. Stop at the last screen
  before the confirmation, screenshot it, and go back. Approving or rejecting a request made
  by this household's own test members is allowed only when the feature brief says so.
- When you ask the Butler for something, ask for information or a draft ("what is on my
  calendar tomorrow", "draft a shopping list"), never for an action outside the app
  ("book", "pay", "email the plumber"). If it offers to send or book, decline.
- Never delete, archive or edit anything you did not create in this test. Never change the
  account's email, password, language, phone or security settings, never sign out other
  devices, never remove a member or change anyone's access.
- Never open a Vault secret or a Passport document beyond its first screen.

## What each role should reach
| Role | Should reach |
|---|---|
| principal | Everything: Butler, Email, Bookings, Inbox, Family, Calendar, Tasks, Deliveries, Kitchen, Inventory, Properties, Staff, Issues, Trips, Local agents, Finance, Health, Passport, Vault, Household setup, Settings, Profile |
| family | Butler, Email, Bookings, Inbox, Tasks, Deliveries, Kitchen, Trips, Local agents, Calendar, Receipts, Health, Passport, Vault, Settings, Profile |
| teen | Own things only: Butler, own Tasks, Deliveries, Wallet, Trips, Local agents, Bookings, own Passport and Vault, Settings, Profile |
| child | Academy, Butler, own Tasks, Rewards, Settings, Profile |
| house_manager | Running the house: Butler, Tasks, Deliveries, Bookings, Inbox, Staff, Properties, Inventory, Kitchen, Issues, Calendar, Finance, Advances, Local agents, Email, Settings, Profile |
| staff | Own work only: Butler, Report an issue, own requests (leave, advance), own Tasks, Kitchen and Inventory at the level they were given, Settings, Profile |
| family_office | **Everything that concerns the principal and the family** (the owner's rule): Finance and Receipts, what waits on the office (approvals, invoices), Staff and their advances and payroll, Properties, Trips and Bookings and their costs, the principal's and family's Calendar, Inbox and Email, Family members, Passport and Vault (documents and their expiry), Health, Tasks, Deliveries, Kitchen, Inventory, Issues, Local agents, the Butler, Settings, Profile |

Also expected, by design:
- Every role but family_office: Pets (on the More page) and the More page's app group
  (Customize tabs, Settings, Help). Principal: Household setup. Principal and family: Invite friends.
- Family members (principal, family, teen, child) have an Identity tab with their own profile pages
  (Family, Home, Table, Stays, Style & gifts, Health opt-in). The Family page there lists the
  household's names and roles: expected. Anything more about another member is a leak.

## Leaks and gaps
- A **leak**: a screen, tab, list item, search result, notification or Butler answer that
  shows your role something outside its row. Severity `blocker`, with the exact text or data
  you saw and how you got there. Most likely for teen, child and staff: try the doors.
- A **gap**: something in your row that you cannot reach, that is locked, empty with no
  explanation, or read-only where your role needs to act. Severity `major`. Most likely for
  family_office, whose row is the owner's rule and may be ahead of the app: for each place
  of its row, say whether it exists for you, can be read, can be acted on.

## Judge it like the person
For every situation of your feature brief, answer in the report: did you get it done
(`yes`, `partly`, `no`), in how many actions, and what a real person in your role would have
expected that the app did not do. A missing step that makes a real household task impossible
is a finding (`major`), even when nothing is broken.

## Report
As in AGENT_BRIEF.md, plus in `findings.json` next to `score` and `issues`:
`"role": "<your account>"`, `"feature": "<the feature brief>"`,
`"situations": [{"title": "...", "done": "partly", "actions": 9, "missing": "..."}]`,
`"leaks": [{"title": "...", "screen": "...", "screens": ["07"], "saw": "what was shown"}]`,
`"gaps": [{"title": "...", "place": "Staff payroll", "state": "missing|locked|read-only|empty", "screens": ["12"]}]`
(empty lists when none) and `"created": ["QA-test ..."]`, every item you created.
Budget: about 50 actions.
