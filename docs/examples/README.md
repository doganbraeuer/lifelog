# Complete examples of the API

One complete JSON file per new answer of [API.md](../API.md). The app and the
backend are built at the same time, the app against a mock. These files keep
the two together: a backend test and an app test read the same file, each
with the pull request that builds the part.

**They belong to the contract.** Changing one is a change of API.md: it goes
into the same pull request as the text and needs the same agreement. In
API.md itself the examples are shortened.

Built and tested in the backend since 2027-01-01: the two answers of
`GET /kinds`, the entry, the series and the `PATCH`. Since 2027-01-02 a test of
the app reads all of them too, except for the request of the `PATCH`: the app
cannot make these changes yet.

| File | What | API.md |
|---|---|---|
| [kinds_health_de.json](kinds_health_de.json) | `GET /kinds?module=health` with `Accept-Language: de`, all ten kinds switched on | [3.33](../API.md#333-kinds-and-their-fields) |
| [kinds_health_en.json](kinds_health_en.json) | the same with `Accept-Language: en` | 3.33 |
| [entry_infusion_card.json](entry_infusion_card.json) | an entry as `GET /entries/{id}` returns it: an infusion card with three rows and two preparations, a lab value without a field, and a value that a person added. The day of the third row was misread (16 instead of 15 June), so its values are not confirmed | [section 2](../API.md#kinds-rows-and-own-dates-proposal-2026-12-26) |
| [series_infusion_card.json](series_infusion_card.json) | `GET /series?module=health` if this entry is the only one | [3.32](../API.md#fields-and-own-dates) |
| [patch_infusion_card.json](patch_infusion_card.json) | `request`: the body of a `PATCH` of this entry; `response`: the answer. It corrects the date of the third row, fills the empty field `next` and removes the added value | [3.5](../API.md#kinds-own-dates-and-added-values) |

Everything in them is invented: the person, the practice, the products and
the values.
