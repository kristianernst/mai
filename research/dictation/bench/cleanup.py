"""Remove only the synthetic clips produced in this lab."""
from pathlib import Path
for split in ("open", "hidden"):
    for n in range(408):
        for suffix in ("wav", "raw"):
            Path(f"work/{split}-{n:03}.{suffix}").unlink(missing_ok=True)
