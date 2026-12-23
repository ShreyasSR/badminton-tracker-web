# Quickstart & Validation

## Setup
1. Create a Supabase project.
2. In the SQL editor, run `db/001` through `db/006` in order.
3. Copy `db/seed_super_admin.sql`, replace `CHANGE_ME` values with your real username and passcode, and run it in the editor. Do not commit that edit.
4. Put the Project URL and anon key into `assets/app.js`.
5. Push to GitHub, then Settings → Pages → Deploy from branch → `main` / root.

## Validation checklist
- [ ] Anon key cannot `select` from any table directly (SC-002).
- [ ] Super admin logs in on `admin.html` and creates an admin and two players with chosen usernames.
- [ ] Duplicate username (different case) is rejected.
- [ ] Admin logs in, creates a session with players, and it appears on the public page without login.
- [ ] A player adds a 2v2 match, and the public page updates within ~1 minute (or after tapping Refresh now).
- [ ] 1v2 and 2v1 matches are accepted; 3 on a side, an empty side, or the same player on both sides is rejected.
- [ ] A player not in the session cannot add a match.
- [ ] Editing a score creates a new version, and History shows before → after and the actor.
- [ ] Choosing an older version in History shows that version's state.
- [ ] Two browsers editing from the same version: second gets a conflict and refreshes.
- [ ] Admin cannot edit another admin's session.
- [ ] After closing, the session leaves the public view and shows under "My sessions" for participants.
- [ ] After 4 hours (simulate by editing `expires_at` in SQL), edits are denied for everyone except the super admin.
- [ ] Only super admin can delete a session or user.
- [ ] Deleting a user keeps their matches, shown by name.
- [ ] 5 wrong passcodes lock the username for 10 minutes.
- [ ] Passcode fields are numeric, max 6 digits, and show the "unique 6-digit passcode" prompt; `123456` and `000000` are refused.
- [ ] Match form: default state Live; typing 21 switches to Completed; scores cap at 50.
- [ ] Live match: + / − work for a participant who is not in the match; no history rows appear for counter taps; Complete match highlights only at 21+ with a 2-point lead.
- [ ] Attendance (admin only): Check in / Check out / Check in all / Edit times / No-show / Undo; the match form lists only checked-in players with the light note until everyone is in.
- [ ] Never-checked-in players show No-show automatically after the session ends.
- [ ] Visitors see the session's admins with the gear icon.
- [ ] New session has Ends at (default +2 h, limits +15 min to +3h30); Edit session can change it; History shows "Changed end time".
- [ ] After the end time: badge says "Ended · entries close in N m", everyone is Checked out, match form lists attendees, matches can still be added for 30 minutes, then the session leaves Live.
