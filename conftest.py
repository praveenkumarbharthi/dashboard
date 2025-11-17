import pytest

@pytest.fixture(scope="session", autouse=True)
def setup_teardown():
    # Setup code here
    yield
    # Teardown code here