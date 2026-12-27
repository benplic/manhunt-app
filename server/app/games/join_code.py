import random

ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
SAMPLE_CODE = "PARK42"
INCOGNITO_SAMPLE_CODE = "MERC42"
RESERVED_SAMPLE_CODES = frozenset({SAMPLE_CODE, INCOGNITO_SAMPLE_CODE})


def normalize(raw: str) -> str:
    return "".join(raw.split()).upper()


def is_valid(raw: str) -> bool:
    code = normalize(raw)
    return len(code) == 6 and all(ch in ALPHABET for ch in code)


def is_reserved_sample(raw: str) -> bool:
    return normalize(raw) in RESERVED_SAMPLE_CODES


def generate(rng: random.Random | None = None) -> str:
    rng = rng or random.SystemRandom()
    for _ in range(20):
        code = "".join(rng.choice(ALPHABET) for _ in range(6))
        if code not in RESERVED_SAMPLE_CODES:
            return code
    return "HUNT42"
