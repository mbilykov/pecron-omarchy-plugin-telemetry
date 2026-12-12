"""The bridge's errors: each kind the widget tells apart in the JSON it reads."""


class BridgeError(Exception):
    pass


class NotConfigured(BridgeError):
    """No station yet. Reaches the widget as "configured": false."""


class SetupError(BridgeError):
    """A setup step failed. kind is "login", "network", "session", "devices",
    "unreachable", "not_found" or "input", and reaches the widget as the
    "setup" field."""

    def __init__(self, kind, message):
        super().__init__(message)
        self.kind = kind


class StoreError(BridgeError):
    """The secret store can't hand over a secret. kind is "unavailable",
    "locked" or "missing", and reaches the widget as the "store" field."""

    def __init__(self, kind, message):
        super().__init__(message)
        self.kind = kind


class WriteRefused(BridgeError):
    """The station answered a write with a failure result."""


class CloudError(BridgeError):
    pass
