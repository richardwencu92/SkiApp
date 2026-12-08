// Set this once the external TestFlight group has a public invitation.
const testFlightURL = "https://testflight.apple.com/join/ESykWayq";
const code = location.hash.slice(1).toLowerCase();
const valid = /^(t-)?([23456789abcdefghijkmnpqrstuvwxyz]{12}|[a-z0-9]{32})$/.test(code);
document.getElementById("invalid").hidden = valid;
if (valid) {
  document.getElementById("invite").hidden = false;
  const displayedCode = document.getElementById("code");
  displayedCode.textContent = code.toUpperCase();
  if (testFlightURL) {
    const install = document.getElementById("install");
    install.href = testFlightURL;
    install.hidden = false;
    document.getElementById("install-unavailable").hidden = true;
  }
  document.getElementById("copy").addEventListener("click", async () => {
    const status = document.getElementById("status");
    try {
      await navigator.clipboard.writeText(displayedCode.textContent);
      status.textContent = "Invite code copied.";
    } catch {
      status.textContent = "Select the invite code above and copy it.";
    }
  });
}
