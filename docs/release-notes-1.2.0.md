# Strength Guru 1.2.0 release notes

> **Draft.** 1.2.0 is not released. There is no tag. These notes describe the source they are committed with, and grow as the work lands.

## What is new

This list compares against the [1.1.0 draft](release-notes-1.1.0.md).

### Supersets

- Group two or more exercises. They are labelled A1, A2, A3, and the next group starts at B1.
- To group them in the plan, open **Edit training day** and tap the link beside an exercise to join it with the one below. The group applies to that weekday in every week. Swapping an exercise keeps its place in the group.
- To group them during a workout, choose **Superset with…** in the exercise menu. The exercise you choose moves beside the current one. Sets you have logged stay, and the plan does not change. **Undo superset** in the same menu takes it back. Both work offline.
- After each set, the app moves to the next exercise in the group. Rest starts after the last exercise of the round. If any exercise in the group is a compound, the compound rest time applies.
- When one exercise has sets left and the others are done, it continues alone with its own rest time. You can switch exercises at any time.
- Shared plan files include the groups. Versions before 1.2.0 refuse such a file and ask for an update. Files for plans without groups still open in older versions.

AI drafts, AI revisions and CSV imports do not create or keep groups. Add them in **Edit training day**.

### Exercise notes

- Choose **Add note** in the exercise menu to keep one note per exercise, up to 100 characters, such as "seat 4, narrow grip". It appears whenever you log that exercise, in every plan.
- Notes sync with your account and need a connection to change. They are not part of shared plan files.

## Upgrading

The database schema is unchanged (version 8), so there is no migration. Groups and notes are stored with the account settings, and in-app backups include them. Follow the [1.0.0 upgrade steps](release-notes-1.0.0.md#upgrading).

Until a device applies the app update, it shows grouped exercises as separate ones. An exercise swapped there does not join the group. Rolling back to an older server keeps the groups and notes in the database, where they have no effect.

`server/test/upgrade_test.dart` opens an account created by an older server, adds groups and notes, and checks that a backup restores them.
