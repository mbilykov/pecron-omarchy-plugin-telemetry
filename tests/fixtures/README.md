# Fixtures

`products.json` holds the data model (TSL) of every product in the Pecron
cloud's catalog, by product key: its name and its properties. It was taken
from the cloud's `getProductList` and `/v2/binding/enduserapi/productTSL?pk=…`
on 2026-12-12, signed in to an EU account, and trimmed to what the bridge
and the vendored `get_product_tsl` read:

- each property's `id`, `code`, `name`, `dataType` and `subType`;
- an ENUM's `specs` as `value` and `name`;
- a STRUCT's or ARRAY's `specs` as each field's `code` and `dataType`;
- a writable number's `min`, `max` and `step`; other numbers' specs are left out.

It holds no account or station data. The F3000LFP the plugin was built
against is `p11wPr`; the others have not been tried on a station. One
product per line, so a refresh shows what changed per product.
