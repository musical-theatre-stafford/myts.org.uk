/**
 * Serialise structured data for a <script type="application/ld+json"> tag.
 *
 * Plain JSON.stringify is NOT safe inside a script tag: a title or blurb
 * containing `</script>` would end the tag early and let the rest run as HTML.
 * Escaping `<`, `>` and `&` (plus the Unicode line/paragraph separators) as
 * unicode escape sequences keeps the JSON identical to parsers while making it
 * impossible to break out of the tag.
 */
const UNSAFE = new RegExp('[<>&' + String.fromCharCode(0x2028, 0x2029) + ']', 'g');

export function jsonLd(data: unknown): string {
  return JSON.stringify(data).replace(
    UNSAFE,
    (c) => '\\u' + c.charCodeAt(0).toString(16).padStart(4, '0'),
  );
}
