# Pinned sources of nodem-client (read by Makefile and the package .mk).
NODEM_CLIENT_REV = f6a8b1fd3ffe5f68119fc7ad894cb12bba542cd7
NODEM_RS_REV     = e92c42bac093fc832a0ec8258c67ac9536931dbd
# virtmach (git dependency of nodem-rs): the client's committed Cargo.lock pins an
# older one that nodem-rs no longer builds with; the vendor script re-locks to this.
VIRTMACH_REV     = d712bdbf7fc85490b52d595361fe31fd080e34fb
