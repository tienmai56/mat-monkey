# Session editor checks

Creation and editing use the same SwiftUI controls for the title, calendar, time choices, field labels/gutters and friend picker. Editing loads the saved values and keeps the existing privacy setting. Selecting a date moves the original session; additional times remain separate sessions with partial-save retries.

On an iPhone simulator or device:

1. Create a session with a custom title, date several months ahead, custom time, location, description, focus items and invited friends. Open it from Home and tap **Edit session**. Check the same title style, calendar, time chips, location/description fields, checklist and friend rail as creation, with all saved values selected.
2. Expand/collapse the calendar and page in both directions. The saved day must be visible initially. Selecting another day replaces the selection; tapping the selected day again keeps it selected. Changing the day preserves the time.
3. Pick a preset time and a custom time through **Other**. Save and reopen: the new date/time and other edits persist. Clear the title and save: it uses **Jiu-Jitsu training**, as creation does.
4. Toggle guests in the rail and through **Search / See all** with more than eight friends. Retained guests keep their RSVPs, removed guests leave the session and new guests receive invitations. Cancel without saving and confirm no changes persist.
5. Add another time. Each schedule uses the same calendar/time controls. Duplicate dates/times block saving; distinct times update the original and create independent sessions. On a partial failure, retry saves only the remaining sessions.
6. Leave the editor open across midnight or a device time-zone change, including with an original date in the past. Confirm the selected calendar day remains selected and saving retains the displayed date/time.

`SessionDaySelectionTests` covers edit preselection/reveal, single selection, past/future moves, original dates outside the creation range, midnight refresh and civil-date preservation across time zones. Existing edit/batch tests cover saved values, guest RSVPs and partial retries. Run with the repository's normal iOS test scheme. Native rendering and XCTest execution require Xcode; syntax parsing alone does not validate layout or type checking.
