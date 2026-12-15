# The Simple DNS Plus HTTP API, version by version

This is what the servers actually do, as recorded by `tools/capture.pl` against one installation
of each version. The recorded requests and answers are in `t/fixtures/capture/<version>/`, and
every statement below can be checked there. Where the vendor's documentation and a server
disagree, this document follows the server.

| Version | Build captured | API | HTTP server |
|---|---|---|---|
| 5.0 | 5.0.125 | v1, 12 commands | built in |
| 5.1 | 5.1.138 | v1, 26 commands | built in |
| 5.2 | 5.2.129 | v1, 26 commands | built in |
| 5.3 | 5.3.104 | v1, 26 commands | Windows http.sys |
| 6.0 | 6.0.120 | v1, 24 documented commands | http.sys |
| 8.0 | 8.0.110 | v1 at the root, v2 under `/v2` | http.sys |
| 9.1 | 9.1.117 | v2 at the root and under `/v2`; v1 optional | http.sys |

## Telling the versions apart

- **`Server` header.** Every version puts the product version there:
  `Simple-DNS-Plus/5.2.129.0`, and from 5.3 on `Simple-DNS-Plus/6.0.120.0 Microsoft-HTTPAPI/2.0`.
  5.0 to 5.3 send it on every answer, including a 401. From 6.0 on it is only on answers to
  authenticated requests; a 401 carries just `Microsoft-HTTPAPI/2.0`.
  9.1 writes its version with three numbers: `Simple-DNS-Plus/9.1.117 Microsoft-HTTPAPI/2.0`.
- **`GET /`.** 5.0 to 6.0 answer 200 with an HTML page. 8.0 and 9.1 answer 301 to
  `/index.html`, and that redirect has no product version.
- **`GET /swagger.json`.** 404 up to 5.3. From 6.0 on it is the definition of whichever API is
  at the root. 8.0 and 9.1 always have the v2 definition at `/v2/swagger.json`.
- **Which API is where, on 8.0 and 9.1.** One option, `HTTPAPI_EnableV1`, decides. When it is
  on (the default on 8.0), v1 is at the root and v2 is under `/v2`. When it is off (the default
  on 9.1), v2 is at the root and v1 is gone. **v2 answers under `/v2` in both cases**, so a
  client that always uses `/v2` never has to care. `GET /zonelist` tells whether v1 is there.
- **`GET /v2/statistics`, one request that tells both.** 5.0 to 6.0 answer 404, and that 404
  has the `Server` header. 8.0 and 9.1 answer 200 with the statistics, whichever way
  `HTTPAPI_EnableV1` is set. So the status says whether the server has v2 and the header says
  which version it is. This is the request the module sends when it has to find out, recorded
  in `00-detect.json`. The answer itself does not hold the version, on any server.
- **`GET /getconfig`, the version in a body.** The configuration that v1 gives starts with
  `<config Version="6.0.120.0" ...>` on 5.1, 5.2, 5.3, 6.0 and 8.0. 5.0 does not have the command,
  and neither does the v1 of 9.1; both answer 404, and so does 8.0 with its v1 switched off.
  Nothing in v2 says the version. The module asks for it when the `Server` header does not
  say the version, and the answers are in `00-detect.json` too.
- **Behind a reverse proxy** it depends on the proxy. Apache 2.4 (`ProxyPass`) hands on the
  `Server` header of the server behind it, tried here with 5.0 and 6.0. nginx does not: its
  documentation says `proxy_pass` drops `Server` and `Date` from the answer and writes its own,
  unless `proxy_pass_header Server;` is set. Neither copies the original value into another
  header. Where the header is lost, the status of `GET /v2/statistics` still tells the API.
- **Content type.** 5.0 to 5.2 write `charset=utf-8`; the http.sys versions write
  `charset=UTF-8`.

## Authentication

These statements were checked by hand with the module and with `curl`, and are not in the
fixtures, which were all recorded with Basic authentication. `xt/live/10-transport.t` switches
6.0, 8.0 and 9.1 to Digest and back when it is asked to.

- 5.0 to 5.2 have Basic authentication and nothing else. From 5.3 on the server has an option
  for it: none, Basic, Digest, or Integrated (NTLM or Kerberos). On 5.3 and 6.0 it is the
  attribute `Auth` of the element `HTTPAPI` in the configuration, and on 8.0 and 9.1 the option
  `HTTPAPI_Auth`: 1 is Basic and 2 is Digest.
- The Basic challenge is `Basic realm="Simple DNS Plus"` on every version.
- The Digest challenge is `Digest realm="Simple DNS Plus", domain="http://host:8053/",
  qop="auth", nonce="...", opaque="12345678"` on 5.3, 6.0, 8.0 and 9.1, where `domain` is the
  URL prefix of the server and a `/`: plain MD5 with `qop=auth`, which LWP and `curl` both
  answer correctly. All of `xt/live` passes against 5.3 and 6.0 set to Digest.
- **Integrated** is `Auth="3"` with `WinUser="true"` on 6.0, the only version it was looked at
  on. The 401 then has two headers, `WWW-Authenticate: Negotiate` and `WWW-Authenticate: NTLM`,
  and the user is a Windows account, not the user ID of the API. The module does not do either
  and says so in its error. It was not tried further.
- **No authentication** is any other value on 6.0: 0, 3 without `WinUser`, 4, 5, 6 and 8 were
  tried, and the server kept each as it was written. Every request is then answered, with
  credentials or without.
- The user name is checked on every version, not only the password.
- **5.0 to 5.2 authenticate the connection, not the request.** After one request with the
  right credentials, every later request on the same connection is answered, with no
  credentials or with wrong ones. 5.3 to 9.1 check each request. It matters behind a reverse
  proxy that keeps its connections to the server open and shares them between clients, as
  Apache does by default: after one authenticated request through it, 5.0 and 5.2 answered
  everybody (5.1 was not tried through a proxy). Such a proxy needs connection reuse turned
  off (`disablereuse=On` on Apache's `ProxyPass`) or its own access control.
- Changing how the API is reached takes effect at once, through `PATCH /options` on 8.0 and
  9.1 (`HTTPAPI_Auth`, `HTTPAPI_Prefix`, `HTTPAPI_EnableV1`) and through `updateconfig` on 6.0
  (`Auth`, `Prefix`): the server restarts its HTTP listener and **the request that made the
  change gets no answer**, only a dropped connection. The change is made all the same.
  **5.3 stops altogether** when `updateconfig` changes `Auth`, twice out of two: the setting
  is saved and is in force once the service is started again (see the last chapter).
- `updateconfig` takes the whole configuration as `getconfig` gives it. 6.0 reads it from the
  body of the request (`text/xml`) or from a form field called `data`; 5.3 reads the form
  field only and answers 406 `Not acceptable` to the body. The answer is 200
  `OK - Updated configuration`. The configuration holds the password of the API in a
  reversible form.

## HTTPS

Checked by hand on 5.3, 6.0, 8.0 and 9.1, with a certificate that each test server signed for
itself.

- 5.0 to 5.2 listen on an address and a port of their own and have plain HTTP only: their
  configuration is `<HTTPAPI Enabled IP Port Password>`.
- 5.3 to 9.1 listen through Windows http.sys, on a URL prefix: `Prefix` in the configuration
  of 5.3 and 6.0, the option `HTTPAPI_Prefix` on 8.0 and 9.1. A prefix that begins with
  `https://` makes it HTTPS. Simple DNS Plus has no setting for the certificate: Windows
  must have one bound to the port (`netsh http add sslcert ipport=0.0.0.0:8053 certhash=...
  appid=...`). The port then answers HTTPS only.
- Everything else is the same as over HTTP: all of `xt/live` passes over HTTPS against each of
  the four versions.
- LWP checks the certificate. One that it cannot check is "certificate verify failed", which
  the module reports as a request that got no answer; `ssl_opts(SSL_ca_file => ...)` on the
  module's user agent, or `PERL_LWP_SSL_CA_FILE` in the environment, names what to trust.

## Text outside ASCII

Also checked by hand, with a TXT record and a comment holding `ñ` and `€`.

- Every version reads requests as UTF-8: URL parameters, forms, JSON and plain-text bodies. A
  byte that is not valid UTF-8 (Latin-1, for example) is not understood; 6.0 stores U+FFFD for
  it.
- **Record data keeps ASCII only.** Any other character is stored as `?`, one per character,
  on every version and by every way of writing a record: a zone file, `addrecord`, and
  `PATCH .../records` in v2. The request still answers 200.
- Comments: 5.0 to 5.3 store `?` there too. From 6.0 on a comment keeps its text, in a zone
  file and in the `Comment` of a v2 record.
- A record name in a zone file: 5.0 to 5.3 store `?` in the name, and 6.0 and 9.1 drop the
  record. An international name goes in its `xn--` form.
- Bytes written as `\DDD` in the data of a TXT record (`"caf\195\169"`) are kept as written by
  every version: that is how text outside ASCII can be stored.
- Answers are UTF-8, as their `Content-Type` says.

## v1: how commands are sent

A command is the path (`/zonelist`, `/addrecord`) and its parameters. For every command tried,
on every version:

- GET with the parameters in the URL works, including commands that change data.
- POST with a form body works, as does POST with the parameters in the URL, and POST with some
  parameters in the URL and the rest in the form.
- POST with no body works for commands without parameters.
  From 5.3 on it must carry `Content-Length: 0`: http.sys answers 411 (Length Required) to a POST
  without a length. 5.0 to 5.2 accept it either way. The same goes for a POST whose form is
  empty, which a client library may send with a `Content-Type` and no length (LWP does):
  `POST /clearcache` answered 411 on 5.3 and 6.0 until it said `Content-Length: 0`.
- The command name is not case sensitive (`/ZONELIST` works).
- `/zonelist/` (trailing slash) is 404 on 5.0 to 5.2 and works from 5.3 on.
- Zone names are not case sensitive, and a trailing dot is accepted.
- Zone data as a plain-text request body (`POST /updatezone?zone=...` with the file as the body)
  works only from 6.0 on; before that the answer is 406. The `data` form parameter works
  everywhere.

Answers are plain text or XML. No v1 command returns JSON; `format=json` is ignored and the
default format comes back.

## v1: commands by version

The 9.1 column is 9.1 with the v1 option switched on.

| Command | 5.0 | 5.1 | 5.2 | 5.3 | 6.0 | 8.0 | 9.1 |
|---|---|---|---|---|---|---|---|
| `status` | yes | yes | yes | yes | yes | yes | yes |
| `zonelist` | `listtype` only | yes | yes | yes | yes | yes | yes |
| `getzone` | yes | yes | yes | yes | yes | yes | yes |
| `updatezone` | yes | yes | yes | yes | yes | yes | yes |
| `removezone` | yes | yes | yes | yes | yes | yes | yes |
| `addrecord`, `updaterecord`, `removerecord` | yes | yes | yes | yes | yes | yes | yes |
| `updatehost` | yes | yes | yes | yes | yes | yes | yes |
| `clearcache` | yes | yes | yes | yes | yes | yes | yes |
| `reloadall`, `loadzone` | yes | yes | yes | yes | undocumented | undocumented | undocumented |
| `zonestatus` | no | yes | yes | yes | yes | yes | yes |
| `suspendzone`, `resumezone` | no | yes | yes | yes | yes | yes | yes |
| `zonegrouplist`, `addzonegroup`, `renamezonegroup`, `removezonegroup` | no | yes | yes | yes | yes | yes | yes |
| `getconfig` | no | yes | yes | yes | yes | yes | no |
| `addaliaszone`, `aliaszonelist` | no | yes | yes | yes | no | no | no |
| `zoneversions`, `getzoneversion` | no | no | no | no | yes | yes | yes |

"Undocumented" means the command answers 200 although the server's own API definition no
longer lists it.

`updateconfig`, `pluginstate`, `getpluginconfig` and `updatepluginconfig` exist from 5.1 on but
were only probed with unknown plug-ins (404); they are not captured yet.

A command a version does not have answers 404, exactly like an unknown zone. The answer cannot
tell the two apart, so the client has to know the command table.

## v1: answers

### Status

`/status` returns text by default, `format=xml` or `format=html` on request. The XML is
`<status><section id text><item id text value valueText? /></section></status>`.

From 5.2 on the XML declaration says `encoding="utf-16"` while the bytes and the `Content-Type`
are UTF-8. A strict XML parser refuses that, so the declaration has to be ignored. 5.0 and 5.1
declare no encoding and write the whole answer on one line.

### Zone list

| Request | 5.0 | 5.1 and later |
|---|---|---|
| `/zonelist` | names, one per line | the same |
| `?listtype=xml` | XML | XML |
| `?format=xml` | ignored: plain names | XML |
| `?listtype=simple`, `primary`, `secondary` | names | names |
| `?listtype=extended` | `P name - group` or `S name primaryIP group` per line | the same |
| `?zonegroup=N` | filters; the `group` attribute is then left out of the XML | the same |

`listtype=xml` is the one spelling that gives XML on every version. When both are given,
`format` wins from 5.1 on.

XML: `<zones><zone name type="primary|secondary" group primaryIP? suspended="true"? /></zones>`.
`suspended` is present only when true. An unknown group gives an empty list, not an error. Lines
end in CRLF.

### Zone file

`/getzone?zone=` returns the zone file as text.

- 5.0 to 5.3 return the file exactly as it was sent, until the first record command touches the
  zone; from then on it is the server's own layout.
- 6.0 and later always return the server's layout: records sorted by name, the owner name left
  blank when it repeats, `IN` only on the SOA line, names relative to the zone, `@` for the zone
  itself, the SOA spread over seven commented lines.
- A secondary zone that has never transferred returns 200 with an empty body.
- A suspended zone is read like any other.
- Record commands set the serial to the date form `YYYYMMDDnn`.
- A zone file whose serial number is not higher than the one the zone has: 5.0 to 5.3 keep the
  file as it was sent, serial number included. 6.0 gave the zone a serial number of the day,
  `YYYYMMDD01`, when it was sent a lower one.

A reader of these files must therefore handle both a hand-written layout and the server's own.

### Zone status (5.1 and later)

`<zonestatus name file serial group suspended loaded type primaryIP? expired? lastRefresh?
nextRefresh? />`

- 5.1 to 5.3 label this XML `text/plain`; 6.0 and later `text/xml`.
- From 6.0 on `file` is `-` (zones are no longer files) and a secondary zone without data has
  `serial="-"`; before that it is `0`.

### Making and changing a zone

`updatezone` is the one command that makes a zone, and the only one that sets its group or the
address a secondary zone is transferred from. Tried on 5.0, 5.2, 6.0 and 8.0 unless a version is
named:

- `zone` and `data` (a zone file) make a primary zone, `zone` and `masterip` a secondary one.
  There is no request that makes an empty primary zone: the caller brings the records.
- Sent for a zone that exists, it replaces that zone: its records with `data`, and with
  `masterip` a primary zone becomes a secondary one.
- `zonegroup` puts the zone in a group. Sent without `data` or `masterip` it is 406: the group
  cannot be changed by itself.
- To change the group of a primary zone, its zone file is read with `getzone` and sent back with
  the new `zonegroup` (`0` takes it out of its group). The file then reads back as it was, with the
  same serial number. Sent back without `zonegroup`, the zone stays in its group.
- For a secondary zone, `masterip` without `zonegroup` puts the zone in no group, so both are
  sent whenever one changes.
- **`zonegroup` is not checked.** Any number is taken, on every version, and the lists then
  report the zone in a group that does not exist. v2 refuses the same with 400.
- A suspended primary zone that is sent again is resumed by 5.2 and stays suspended on 5.1, 6.0
  and 8.0. A secondary zone that is sent its `masterip` again is resumed on every version tried.
- `data` for a secondary zone answers 200 on every version from 5.0 to 8.0 and **makes the zone
  a primary one** with the records that were sent. In v2, `PUT .../masterfile` and
  `PATCH .../records` for a secondary zone are 400 `Cannot update records for secondary zone`
  on 8.0 and 9.1, and the zone stays as it was. `addrecord` to one is 406 `zone is not
  primary`, from 5.1 to 8.0. The module asks what the zone is before it sends a zone file, and
  refuses.
- Every command that changes something works as a POST with a form: `updatezone` and
  `removezone` on every version, `suspendzone`, `resumezone` and the zone group commands from 5.1.

`/status` as text starts with `Simple DNS Plus (NAME) - Status` on every version, NAME being the
name of the server: the same name that v2 puts in the SOA and NS records of a zone it makes
without data.

### Zone groups (5.1 and later)

- `addzonegroup?name=` answers with the new id as plain text. Ids are not reused.
- `zonegrouplist` gives `id name` lines, or `<zonegroups><zonegroup id name /></zonegroups>`.
- **`removezonegroup` on a group that has zones removes those zones too**, without a warning.
- **`removezonegroup?id=0` on 5.2 and 5.3 removes every zone that is in no group**: see
  [Requests that destroy data](#requests-that-destroy-data). 6.0 answers 406
  `zone group 0 not found`. It was not tried on 5.1.
- 5.0 has no group commands, but its `updatezone` accepts `zonegroup` and its lists report it.
- 5.3 writes a group name in lower case when the name comes in the URL of a GET:
  `addzonegroup?name=Capture group` is stored as `capture group`. The same name in the form of
  a POST keeps its case, as it does on every other version either way. So the module sends
  these commands as a POST.
- A name is unique whatever its case: with `Customers` there, `addzonegroup` and
  `renamezonegroup` answer 406 `group name already exists` to `CUSTOMERS` (5.2, 5.3, 6.0).
  Renaming a group to the name it has, or to that name in another case, answers 200.
- A name is otherwise kept as it is sent, with characters outside ASCII and with spaces at
  its ends (5.2, 5.3, 6.0).
- `renamezonegroup` and `removezonegroup` answer 406 `zone group N not found` for an id that no
  group has, and 406 `Invalid 'id' parameter` for one that is not a number. `renamezonegroup`
  answers that for `id=0` as well.

### Alias zones (5.1 to 5.3 only)

`addaliaszone?zone=&aliasfor=` and `aliaszonelist?zone=` (`<aliaszones for><zone name group
/></aliaszones>`). An alias shows in the zone list as an ordinary primary zone and shares the
file of its target. Asking for the aliases of an alias returns the target.

### Zone versions (6.0 and later)

`zoneversions?zone=` gives `<zoneversions zone><version serial timeutc current description
/></zoneversions>`, and `getzoneversion?zone=&serial=` gives that version's zone file.

- The versions are listed from the first to the last, through v1 on 6.0 and 8.0 and through
  v2 on 8.0 and 9.1. `current` is `true` for one of them and `false` for the others.
- A zone that was just made has one version, `Zone added through HTTP API (v. 1)`. Each
  change leaves another, described by the command that made it: `Zone updated by HTTP API
  v. 1 'addrecord' command`. v2 writes `Zone added through HTTP API (v. 2)` and `Zone updated
  through HTTP API (v. 2)`, whatever the request.
- A suspended zone has its versions as any other.
- A version that is not there, and the versions of a zone that is not there, are 404 through
  both. `getzoneversion` without `serial` is 406. v2 answers 400 `Error parsing serial number`
  to a `version` that is not a number.

### Changing records

| Command | Meaning | Answer |
|---|---|---|
| `addrecord` zone, name, type, data, ttl?, comment? | adds one record | `OK - Added A-record for www.example.com to zone example.com` |
| `updaterecord` same parameters | replaces every record of that name and type; creates it when there is none | `OK - Updated ...` (5.0 writes `OK - Update`) |
| `removerecord` zone, name, type, data? | removes the matching record, or every record of the name and type without `data` | `OK - Removed A-record(s) ...`, also when nothing matched |
| `updatehost` host, data?, comment? | sets the only address of a host of its kind, finding the zone itself; A or AAAA by the form of the address | `OK - Updated A-record host=address (zone=...)` |

- A record name without a trailing dot is relative to the zone, even when it already ends with
  the zone name: `nodot.example.com` in `example.com` becomes `nodot.example.com.example.com`.
  `@` is the zone itself.
- The type is not case sensitive.
- 5.0 does not keep the `comment` of `addrecord` and `updaterecord`: it writes one of its
  own on the record, `Added via HTTP API at <date and time>`. From 5.1 on the comment that
  was sent is kept. A comment in a zone file is kept by 5.0 too.
- A record added with no `ttl` has the `$TTL` of the zone file, on 5.0 to 6.0: it is written
  with no TTL on its line, and answered over DNS with that `$TTL`.
- `removerecord` reads `data` as `addrecord` does, so a record is found by what its data
  means and not by its text: `2001:DB8:0:0:0:0:0:1` removes the record written as
  `2001:db8::1`, and `10 mail` the MX record of `10 mail.example.com.` in `example.com`. A
  domain name in the data of a record that has no dot at its end is completed with the name
  of the zone.
- `addrecord` to a zone that is not there is 406 `zone does not exist`, where reading its
  zone file is 404.
- Each command is one change. Of several commands, the ones before a refused one are done.
- `updatehost` without `data`, with empty `data`, or with data that is not an address removes
  the host's addresses and answers 200. A mistyped address therefore deletes the record. The
  v1 of 9.1, when it is switched on, does the same; it is the v2 form of the request that
  stops that server (see the last chapter).
- `updatehost` replaces the records of the type of the address and leaves the other type: a
  host that is given an IPv4 address keeps its AAAA records. Several A records become the one.
  Without `data` it removes the A and the AAAA records, and answers 200 when there were none.
  The other records of the name stay in every case.
- `updatehost` has no `ttl`: one that is sent is ignored. The record is written with no TTL on
  its line, also when it replaces a record that had one, so it has the `$TTL` of the file.
- 5.0 does not keep the `comment` of `updatehost`, and writes none of its own. From 5.1 on it
  is kept.
- The zone is the longest primary zone that the name ends with, and the name of a zone is a
  host of it. The answer names the zone: `(zone=example.com)`. The name is taken with a dot
  at its end and in any case. A name in no primary zone, a secondary zone included, is 406
  `hostname not in any primary zone here`. A host of a suspended zone is updated as any other.
- A name that has a CNAME record: 406 `CNAME-record already exists for name`.
- The parameters are read from a form as well as from the URL.
- All of the above is the same on 5.0, 5.2, 5.3, 6.0 and 8.0, and on 5.1 as far as its
  recording goes.

Record types `addrecord` accepts:

| Type | 5.0 | 5.1 | 5.2 | 5.3 | 6.0 | 8.0 | 9.1 |
|---|---|---|---|---|---|---|---|
| A, AAAA, AFSDB, CNAME, DNAME, HINFO, LOC, MX, NAPTR, NS, PTR, RP, SPF, SRV, TXT | yes | yes | yes | yes | yes | yes | yes |
| DS | no | no | yes | yes | yes | yes | yes |
| TLSA | no | no | no | yes | yes | yes | yes |
| CAA | no | no | no | no | yes | yes | yes |
| HTTPS, SVCB | no | no | no | no | no | no | yes |
| ALIAS, SSHFP | no | no | no | no | no | no | no |
| URI | no | no | no | no | no | no | no |

"No" here means the sample record was refused, with `invalid record type` or, for SSHFP on every
version, ALIAS from 5.3 on and DS on 5.1, `invalid record data`. Several other spellings of the
data were tried by hand on 6.0 and refused the same way. v2 gives the same table on 8.0 and 9.1.

Every type of the table of the next section was later sent with `addrecord` to 5.0, 5.2, 5.3,
6.0 and 8.0, and with a v2 `PATCH` to 8.0 and 9.1, each to the versions that keep it in a zone
file: all were taken and read back with their type. 5.1 was also sent each type that it drops
in a zone file, and refused them all: CAA, HTTPS, SVCB and TLSA with
`invalid record type`, and DHCID, DLV, DS, NSEC, NSEC3, NSEC3PARAM, CERT, DNSKEY and RRSIG with
`invalid record data`. So a version takes in one record what it keeps in a zone file, with one
exception: the generic form of RFC 3597 (`TYPE65534` with `\# 4 0A000001`), which every version
keeps in a zone file, is refused by `addrecord`, `updaterecord` and `removerecord` with data
(406 `invalid record data`) and by a v2 `PATCH` that has its data (400 `Failed to parse record data`). Such a record is removed by its name and type, without
data, through both.

The data that reads back is the server's way of writing what was sent: hexadecimal in capitals
(DS, DLV), `0 07` for `0 7` in a LOC record, an NSAP address without its dots, base 32 in
small letters (NSEC3), quotes around a TXT text that had none.

#### Records of one name and type with different TTLs

Each record keeps the TTL it was given, and the records of one name and type are answered
with one TTL in a DNS query, as RFC 2181 wants. Asked over DNS after adding two A records of
a name with different TTLs:

| | 5.0, 5.1, 5.3, 6.0, 8.0 | 9.1 |
|---|---|---|
| TTL of both records in the answer | the lowest of the two | the one of the first record |

The zone file that 6.0, 8.0 and 9.1 write has one TTL at most for such a set, on its first
line, and none on the lines after it, which a reader takes for the `$TTL` of the file (8.0 and
9.1 themselves do, when they are sent such a file). So the TTL of each record of the set is not
in the file: 8.0 and 9.1 list the TTL of each in `GET .../records`, and on 6.0 there is no way
to read them. 8.0 answers a DNS query as 6.0 does, whichever API the records were added
through. 5.1 and 5.3 write the TTL of each record on its line; what 5.0 and 5.2 write was not
looked at. On 5.1 that is so for records that were added one by one: records of a set that came
in a zone file all have the lowest TTL of the set once the server writes the zone again.

### Record types in a zone file

`updatezone` answers 200 for a zone file that has records of types the server does not have,
and for lines that are not records at all. **It then drops those records without saying so.**
The table above holds for zone files too: what `addrecord` refuses, a zone file loses.

- 6.0 and later drop them at once; reading the zone back shows them gone. v2 does the same
  (`PUT .../masterfile` answers 200).
- 5.0 to 5.3 return the file as it was sent, so the records look stored. They are gone after
  the next record command on the zone.
- A record in the generic form of RFC 3597 (`TYPE65534 \# 4 0A000001`) is kept by every version.
  That form is a way to store a type the server does not know.
- 5.0 adds a comment of its own to records made by `addrecord`
  (`;Added via HTTP API at 12/9/2026 9:11:33 PM`).

A client that sends a zone file can only know what was kept by reading the zone back.

More types were tried in a zone file alone, one record of each, on every version. 8.0 did
with each of them what 6.0 does, through both of its APIs:

| Type | 5.0 | 5.1 | 5.2 | 5.3 | 6.0 | 8.0 | 9.1 |
|---|---|---|---|---|---|---|---|
| A6, ATMA, MB, MG, MINFO, MR, NSAP, RT, X25 | kept | kept | kept | kept | kept | kept | kept |
| DHCID, DLV, NSEC, NSEC3, NSEC3PARAM | dropped | dropped | kept | kept | kept | kept | kept |
| CERT, DNSKEY, RRSIG | dropped | dropped | dropped | dropped | dropped | dropped | kept |
| APL, CDNSKEY, CDS, CSYNC, EUI48, EUI64, GPOS, IPSECKEY, ISDN, KEY, KX, OPENPGPKEY, PX, SIG, SMIMEA, WKS | dropped | dropped | dropped | dropped | dropped | dropped | dropped |

A second form of SSHFP (`4 2` and 64 hexadecimal digits) was dropped like the first. "Dropped"
is what happened to the one record that was sent: a type may have another form that a server
keeps. `SimpleDNSPlus::RecordTypes` holds both tables as the first version that keeps each
type, and `xt/live/31-zone-files.t` sends every one of them to every server it is given.
These types were not tried with `addrecord` or through the records of v2, but on 5.1, which
refuses those of the last line.

ISDN is one with another form. The record that every version was sent had one text, the number
(`"150862028003217"`), and 5.1 refuses that with `addrecord` as `invalid record data`. With two
texts, the number and the subaddress (`"150862028003217" "004"`), 5.1 keeps it, in a zone file
and with `addrecord`. The other versions were not sent that form.

## v1: errors

| Status | When | Body |
|---|---|---|
| 401 | no or wrong credentials | 5.0 to 5.2: `*Error 401 Authorization Required*`; 5.3, 6.0: `Unauthorized`; 8.0, 9.1: empty |
| 404 | unknown zone, unknown command, unknown version or plug-in | 5.0 to 5.2: `*Error 404 Document Not Found*`; 5.3, 6.0: `Not Found`; 8.0, 9.1: empty |
| 406 | missing or invalid parameter | either a specific `*Error: ...*` line, or the generic `*Error 406 Not Acceptable*` (5.0 to 5.2), `Not acceptable` (5.3, 6.0), empty (8.0, 9.1) |

Specific messages seen, the same on every version that has the command:
`'name' parameter is required` (also `type`, `data`, `host`), `invalid record data`,
`invalid record type`, `invalid TTL value`, `record name does not end with zone name`,
`zone does not exist`, `zone is not primary`, `Record already exists`,
`New record conflicts with existing records with same name`,
`hostname not in any primary zone here`, `group name already exists`,
`zone group N not found`, `Invalid 'id' parameter`.

Things to know:

- `addrecord` to an unknown zone is 406 `zone does not exist`, while `getzone` of an unknown
  zone is 404.
- 5.0 does not check zone data: `updatezone` with text that is not a zone file answers 200 and
  creates the zone. 5.1 and later answer 406.
- 5.0 appends the success line to two error answers
  (`*Error: Record already exists*OK - Added A-record ...`) with status 406. The record is not
  added; the status code is the thing to trust.
- `suspendzone` and `resumezone` succeed when the zone is already in that state.

## v2: how requests are sent

v2 is the same on 8.0 and 9.1 for everything below unless a difference is named. Paths are
written without the `/v2` prefix.

- JSON in and out, except zone files, which are plain text both ways.
- A change answers 204 with no body, or 200 with the zone's new serial number as a bare JSON
  number (`2026120904`) when it changed zone data.
- Errors are a status code and one line of plain text, never JSON.
- Paths are not case sensitive, a trailing slash is accepted, and zone names are not case
  sensitive and may end in a dot.
- 9.1 compresses an answer when the request has `Accept-Encoding: gzip`; 8.0 does not.
- Parameters of `updatehost` must be in the URL; a form body is not read.
- A POST, PUT or PATCH without a body must carry `Content-Length: 0`, or the answer is 411.

## v2: endpoints

| Request | Does | Answer |
|---|---|---|
| `GET /statistics` | what v1 `status` returns | `{Sections:[{ID,Text,Items:[{ID,Text,Value,ValueText?}]}],ReqPerSec:[60 numbers]}` |
| `GET /options`, `PATCH /options` | reads every server option, changes the ones sent | object of about 100 keys, a few of them lists; 204 |
| `GET /ipblock`, `PUT /ipblock` | IP blocking rules | `{AutoBlock:{...},Blocked:[],Trusted:[]}` |
| `GET /plugins`, `PUT /plugins`, `GET /plugins/{id}/state` | plug-in instances | `{Instances:[]}` plus `First` on 8.0 or `LocalZones` on 9.1 |
| `DELETE /cache` | clears the cache | 204 |
| `GET /zonegroups`, `PUT /zonegroups` | reads or replaces the whole list of groups | `[{ID,Name}]` |
| `GET /zones` | zone list; filters `type`, `group`, `suspended`, `account` | `[{Name,Type,IDN?,Suspended?}]` |
| `GET /zones/{zone}` | zone settings | `{Type,Group?,PrimaryIP?,Suspended?,DefaultTTL?}` |
| `PUT /zones/{zone}` | creates the zone or replaces its settings | 204 |
| `DELETE /zones/{zone}` | removes the zone | 204 |
| `GET /zones/{zone}/state` | serial, and refresh times for a secondary | `{Serial,Expired?,LastRefresh?,NextRefresh?}` |
| `GET /zones/{zone}/records`, `PUT`, `PATCH` | reads, replaces or changes records | `[{Name,Type,TTL,Data,Comment?}]` |
| `GET /zones/{zone}/masterfile`, `PUT` | reads or replaces the zone as a zone file | text |
| `GET /zones/{zone}/versions` | stored versions | `[{Serial,TimeUTC,Current,Description}]` |
| `POST /zones/{zone}/suspend`, `/resume` | suspends or resumes | 204 |
| `GET /zones/{zone}/dnsseckeys`, `GET`, `PUT`, `DELETE .../{id}` | DNSSEC keys | `{ID,Type,Created,Algorithm,KeySize,KeyTag,Notes?,NoSign?}` |
| `POST /zones/{zone}/dnssecsign?expire=days` | signs the zone | 204 |
| `GET /zones/{zone}/dnssecds` | DS records for the parent zone; `digest=1`, `2` or `4` | `[{KeyTag,Algorithm,AlgorithmNumeric,DigestType,DigestTypeNumeric,Digest,MasterFileData}]` |
| `POST /updatehost?name=&ip=&ttl=&comment=` | sets the addresses of a host | 204 |

`records` and `masterfile` take `?version=serial` to read a stored version.

## v2: things to know

### Zones

- `PUT /zones/{zone}` with `{}` creates a primary zone with a default SOA and NS made from the
  server's name. `{"Type":"Secondary","PrimaryIP":"..."}` creates a secondary; without
  `PrimaryIP` it is 400.
- The same request on an existing zone replaces its settings: a setting left out goes back to
  its default (`Suspended` left out resumes the zone), and sending another `Type` turns a
  primary zone into a secondary.
- **Turning a secondary zone into a primary one stopped the service of 8.0.110**: see "Requests
  that stop the server". The other direction works on 8.0 and 9.1.
- The settings that are as in a new zone are left out of `GET /zones/{zone}`: a zone in no group
  that is not suspended is `{"Type":"Primary"}`. `Group`, `Suspended` and `DefaultTTL` are there
  only when set, and `"Group":0` and `"Suspended":false` are accepted in a `PUT`.
- `DefaultTTL` is set with the other settings and goes back to the server's own when a `PUT`
  leaves it out.
- The new primary zone has `$TTL 10800`, the SOA
  `NAME. nobody.invalid. YYYYMMDD01 10800 3600 1209600 3600` and the NS `NAME.`, NAME being the
  name of the server and the serial number the day on the server.
- `GET /zones/{zone}/state` is `{"Serial":N}` for a primary zone. A secondary zone that was never
  transferred has `{"Serial":null,"Expired":true,"LastRefresh":"1970-01-01T00:00:00",
  "NextRefresh":"0001-01-01T00:00:00"}`.
- `PUT .../masterfile` or `PUT .../records` on a zone that does not exist creates it. On 9.1
  the zone that `PUT .../masterfile` makes has `"DefaultTTL":10800` among its settings,
  whatever the `$TTL` of the file, where one made by `PUT /zones/{zone}` has no `DefaultTTL`.
- `PUT .../masterfile` on a zone that is there leaves its settings as they are: it stays in its
  group, and suspended when it was.
- `GET .../masterfile` of a suspended zone gives its zone file, and of a secondary zone that was
  never transferred 200 with an empty body, as v1 does.
- `Type` is `Primary` in zone settings and `primary` in the zone list.
- An unknown setting is ignored (204), and so is an unknown `type` filter on the list, which
  then returns every zone.
- **A zone name is not checked.** `PUT /zones/not a zone name!` answers 204 and creates a zone
  called `notazonename!`.
- `GET .../records` of a suspended zone gives its records, as `GET .../masterfile` gives its
  zone file.
- An IDN zone has its Unicode form in `IDN` next to the `xn--` name.

### Zone groups

There is one request for everything: send the complete list. Every item needs `ID` and `Name`,
and the client chooses the ID. A list that leaves out a group with zones is refused (400
`Cannot delete zone group N because it contains one or more zones`), unlike v1
`removezonegroup`, which removes the zones.

- Two items with the same `ID` or the same `Name` are refused: 400
  `Failed to parse zone groups: An item with the same key has already been added.` (8.0, 9.1).
  Names that differ only in case are the same name (8.0, 9.1).
- A name is kept as it is sent, with characters outside ASCII and with spaces at its ends
  (8.0, 9.1).
- Since the request replaces every group, a client that changes one reads them all first and
  sends them back. Two clients doing that at once can undo each other's change.

### Records

- `Name` is always the full name without a trailing dot (`www.example.com`); a trailing dot is
  accepted. A relative name or `@` is refused: `Does not belong in zone`. This is the opposite
  of v1, where names are relative.
- `Type` must be upper case here; v1 accepts lower case.
- A record added with no `TTL` gets the `DefaultTTL` of the settings of the zone, which is
  10800 on 8.0 and 9.1 for a zone made of a zone file, whatever the `$TTL` of that file: the
  record is written with `10800` on its line under a `$TTL 7200`. Through v1, such a record
  has the `$TTL` of the file, on 8.0 too.
- `PATCH` takes a list of changes applied together: an item adds a record, and an item with
  `"Remove":true` removes the records that match what it names (name; name and type; or name,
  type and data). One bad item refuses the whole list, and the message names it:
  `Failed to parse patch item 2: Failed to parse record data`.
- Adding a record that exists is 400 `Patch item 1 conflicts with existing/previous record`;
  removing one that does not exist succeeds.
- There is no "replace" as in v1 `updaterecord`; it is a removal and an addition in one list.
- Setting the serial number is done by replacing the SOA record.
- 9.1 keeps a comment on the SOA record and returns it in `records`, but does not write it in
  the zone file. 8.0 keeps no comment on the SOA at all.
- `PUT .../records` without an SOA is 400 `Missing SOA record`.
- A zone file whose serial is not higher than the stored one does not keep its serial. 8.0
  uses the stored serial plus one, also when the file is identical to what is stored. 9.1
  reused the stored serial and emptied the zone's version history, as the description of the
  remaining version says. Sent a serial lower than the stored one, 9.1 gave the zone a serial
  of the day, `YYYYMMDD01`.

### Host update

`ip` may hold several addresses separated by commas, IPv4 and IPv6 together. Without `ip`, or
with an empty one, the host's addresses are removed. The v1 parameter names (`host`, `data`)
are not understood: 400 `Host name is required`.

- The addresses that are sent become the only ones of the host: its A and its AAAA records are
  all replaced, so a host that is given an IPv4 address alone loses its AAAA records. This is
  not what v1 `updatehost` does. The other records of the name stay.
- `ttl` and `comment` go to each record. Without `ttl` a record gets the `DefaultTTL` of the
  zone (10800), also when it replaces a record that had another.
- The zone is found as through v1: the longest primary zone that the name ends with, the name
  of a zone included, with a dot at its end or not and in any case.
- 400 `Host name not in any primary zone` for a name in no zone, in a secondary zone, and in a
  **suspended** zone, which v1 updates. 8.0 does both, each through its own API.
- A name that has a CNAME record: 400 `IP 192.0.2.7 in conflict`.
- Removing the addresses of a host that has none is 204.
- The same address twice in `ip` is 400 `IP 192.0.2.7 in conflict`, also when it is written in
  two ways (`192.0.2.7,192.000.002.007`, or an IPv6 address in full and in short).
- All of this is the same on 8.0 and 9.1.

### DNSSEC

- The client chooses the key ID in the URL. `{}` is enough: the defaults are a ZSK,
  `RSASHA256`, and only 512 bits, so a client should always send `KeySize`.
- `Type` is `KSK`, `ZSK` or `Simple` (a key that signs both the keys and the zone), in any
  case; the answer has it as written here. Anything else, `CSK` included: 400
  `Could not create/update key with specified parameters`.
- `Algorithm` is a name, in any case. The number (`8`) is refused, and so were
  `ECDSAP256SHA256` and `ED25519` on both versions. 9.1 made keys with `RSASHA1`,
  `RSASHA256` and `RSASHA512`.
- `PUT` on an ID that exists changes `Notes` and `NoSign` and nothing else: the type, the
  algorithm and the size stay as they were, and the answer is still 200. `PUT` answers
  with the key. `Notes` as an empty text and `NoSign` as `false` take them out of the key.
- The ID is found whatever the case of its letters, and is **not URL-decoded** (8.0 and 9.1): a
  `PUT` to `.../dnsseckeys/my%20key` makes a key whose ID is `my%20key`, and the same
  path finds it again. So an ID with a space, a letter outside ASCII or anything else
  that a client has to escape cannot be made as it was meant, and a key that was given
  such an ID in the GUI cannot be reached. The module only takes IDs that need no escaping.
- An unknown key: 404 with no body, for `GET` and `DELETE`. An unknown zone: 404
  `Zone not found`.
- `NoSign` is what the GUI calls "DNSKEY only": the key is published in the zone and signs
  nothing.
- `dnssecsign` needs `expire`; without it: 400 `Invalid 'expire' value`. It needs a `ZSK`
  or `Simple` key that signs: with none, 400 `Zone has no on-line DNSSEC keys` (no keys at
  all) or `Keys do not include any ZSK or Simple keys (or they have the DNSKEY-only option
  set)`. A secondary zone: 400 `Zone is secondary`. 100000 days were accepted.
- Signing again replaces the signatures. With a `KSK` or `Simple` key among the keys, all
  DNSSEC records are removed and made again; the help file says that with `ZSK` keys only,
  the `DNSKEY` records and their signatures are left alone.
- Deleting a key changes nothing in the zone: its `DNSKEY` record and the signatures stay
  until the zone is signed again.
- `dnssecds` is made from the `DNSKEY` records in the zone as it was last signed, not from
  the list of keys: a zone that was never signed gives `[]` whatever keys it has, a new
  `KSK` has no DS record until the zone is signed, and a deleted one keeps its own until
  then. `digest=3`: 400 `Invalid digest value`.

### Options

`PATCH /options` answers 204 for an option name that does not exist. `HTTPAPI_Password` and
`Remote_Password` come back in a reversible form; the fixtures have them blanked.

`PATCH /options` is a JSON merge patch: only what is sent changes. `PUT /ipblock` and
`PUT /plugins` replace everything, and sending back what `GET` gave answers 204 and changes
nothing. What these three do with a value of the wrong JSON type (`1` for `true`, `"53"` for
`53`) was not tried, on purpose: the module writes each value in the type the server has it in
and never sends another.

### Statistics

The sections are the same on every version and in both APIs (`general`, `InReq`, `DropReq`,
`OutResp`, `OutReq`, `InResp`); the items in them are not (25 to 35 of them, by version). On
8.0 the XML of v1 and the JSON of v2 have the same sections and items. Every `value` seen was
a whole number. `ReqPerSec` is only in v2.

### Errors

| Status | When | Body |
|---|---|---|
| 401 | no or wrong credentials | empty |
| 400 | anything wrong with the request | one line, such as `Error parsing JSON or data`, `Unknown zone group ID`, `No DNS records found`, `Cannot update records for secondary zone`, `Zone is secondary`, `Host name not in any primary zone` |
| 404 | unknown zone | `Zone not found` |
| 404 | unknown path | `URL path does not exist` |
| 404 | unknown key | empty |
| 404 | unknown version, unknown plug-in | `Zone version not found`, `Plug-in not found` |

Unlike v1, an unknown zone and an unknown path can be told apart.

## v1 and v2 side by side

| | v1 | v2 |
|---|---|---|
| Record name | relative to the zone, or absolute with a trailing dot | always the full name |
| Record type case | any | upper case |
| Replace the records of a name and type | `updaterecord` | a removal and an addition in one `PATCH` |
| Add a record that exists | 406 | 400 |
| Remove a record that does not exist | 200 | 200 |
| Zone group ids | chosen by the server | chosen by the client |
| Remove a group that has zones | removes the zones too | refused |
| Unknown zone | 404, like an unknown command | 404 `Zone not found` |
| Bad parameter | 406 | 400 |
| Host update parameters | `host`, `data` (one address) | `name`, `ip` (several addresses), `ttl` |
| Host update replaces | the records of the type of the address | the A and the AAAA records |
| Host update in a suspended zone | done | 400 |
| Suspend an already suspended zone | 200 | 204 |
| DNSSEC, IP blocking, single options | no | yes |
| Alias zones | 5.1 to 5.3 only | no |

The `both-*` fixtures of 8.0 hold the same zone read through both APIs.

## Requests that stop the server

Each of these stopped the whole Simple DNS Plus service on the build named, DNS included, until
it was restarted by hand. A client must never send them.

| Build | Request |
|---|---|
| 5.3.104 | `OPTIONS /zonelist` |
| 8.0.110 | `PUT /v2/zones/{name}/masterfile` with an empty body |
| 9.1.117 | `POST /v2/updatehost` with an `ip` that is not an address |
| 8.0.110 | `PUT /v2/zones/{zone}` with `"Type":"Primary"` for a secondary zone that has no records |
| 5.3.104 | `POST /updateconfig` with another `Auth` for the HTTP API |

The last one was found with a zone that the same request had turned from primary to secondary a
moment before, so it had never been transferred. The request got no answer, the zone was left as
a primary zone with an empty zone file, and the service stopped at the next request. It was not
tried again: not on 9.1, and not with a secondary zone that has records.

The one of 5.3 is a failed answer: the server takes the new setting, restarts its listener and
then cannot finish answering the request that asked (`Cannot close stream until all bytes are
written`, says its error report). 6.0, 8.0 and 9.1 drop the connection at that point and go on.

`OPTIONS` was not tried on 5.1.

For the module this means: never send `OPTIONS`, never send an empty zone file, check addresses
before sending them, and never ask for another type for a zone. It has no method for
`updateconfig`.

## Requests that destroy data

These answer as if nothing were wrong and remove far more than they say.

| Version | Request | What it does |
|---|---|---|
| 5.2, 5.3 | `removezonegroup?id=0` | Answers 200 `OK - zone group removed` and **deletes every zone that is in no group**, which on most servers is every zone |
| v1, 5.1 and later | `removezonegroup?id=N` for a group that has zones | Deletes those zones with the group, and answers 200 |

0 is not a zone group: it is what a zone in no group has for one, so the first is the second
applied to the zones that have no group. It was found on 2026-12-10 with a server that had no
zones, and then confirmed with one zone made for it. 6.0 answers 406 `zone group 0 not found`.
It was not tried on 5.1 or 8.0, nor on 9.1 with its API v. 1 turned on. The API v. 2 has no such
request: its list of groups has no item for 0, and it refuses to drop a group that has zones.

For the module this means: refuse 0 for the number of a group before anything is sent, and look
for the zones of a group before asking to remove it, on every version.
