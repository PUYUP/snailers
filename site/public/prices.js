// Dollars for everyone, rupiah in Indonesia: the price there is one of its own, not the dollars
// converted. Told by the time zone of the device, as in the app: nobody's place is looked up.
// Without this script the dollars stay.
if (/^Asia\/(Jakarta|Pontianak|Makassar|Ujung_Pandang|Jayapura)$/.test(
  Intl.DateTimeFormat().resolvedOptions().timeZone,
)) {
  for (const price of document.querySelectorAll("[data-idr]")) price.textContent = price.dataset.idr;
}
