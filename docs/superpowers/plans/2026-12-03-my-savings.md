# My Savings Implementation Plan
**Goal:** Add an offline savings calendar to the existing Android dashboard.
**Architecture:** Separate savings ledger, Flutter page, Android private persistent storage via method channel.
**Constraints:** Existing converters unchanged; MMK whole amounts; no saving-since or closing-balance label; selected month opening and totals; green/red/split dates; selected date details and fixed entry buttons.
- [ ] Add ledger tests for month rollover, multiple entries, validation and serialization.
- [ ] Implement ledger and Android persistence; refuse writes on storage failure.
- [ ] Add calendar, date selection, entry/edit/delete and dashboard navigation.
- [ ] Check source, run Flutter tests if SDK available, commit and push.
