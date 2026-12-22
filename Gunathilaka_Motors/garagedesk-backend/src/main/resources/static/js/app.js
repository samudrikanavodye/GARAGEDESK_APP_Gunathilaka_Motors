// Small behaviours for the staff pages. Loaded as a file so the Content-Security-Policy can forbid inline scripts.
document.addEventListener('click', function (e) {
  var printButton = e.target.closest('[data-print]');
  if (printButton) { e.preventDefault(); window.print(); }
});
