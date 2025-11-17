"""Basic test to verify pytest setup."""

def test_hello_world():
    """Simple test to ensure pytest is working."""
    assert 1 + 1 == 2


def test_string_operations():
    """Test basic string operations."""
    message = "Hello, World!"
    assert message.lower() == "hello, world!"
    assert len(message) == 13


def test_list_operations():
    """Test basic list operations."""
    items = [1, 2, 3, 4, 5]
    assert len(items) == 5
    assert sum(items) == 15
    assert max(items) == 5
