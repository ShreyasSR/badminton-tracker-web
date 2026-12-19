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
- [ ] Admin logs in, creates a game with players, and it appears on the public page without login.
- [ ] A player adds a 2v2 match, and the public page updates within ~5 s.
- [ ] 1v2 and 2v1 matches are accepted; 3 on a side, an empty side, or the same player on both sides is rejected.
- [ ] A player not in the game cannot add a match.
- [ ] Editing a score creates a new version, and History shows before → after and the actor.
- [ ] Choosing an older version in History shows that version's state.
- [ ] Two browsers editing from the same version: second gets a conflict and refreshes.
- [ ] Admin cannot edit another admin's game.
- [ ] After closing, the game leaves the public view and shows under "My games" for participants.
- [ ] After 4 hours (simulate by editing `expires_at` in SQL), edits are denied for everyone except the super admin.
- [ ] Only super admin can delete a game or user.
- [ ] Deleting a user keeps their matches, shown by name.
- [ ] 5 wrong passcodes lock the username for 10 minutes.
