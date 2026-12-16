import multiprocessing
import sys

from riffline.cli import main

if __name__ == "__main__":
    multiprocessing.freeze_support()  # song analysis runs in a child process (PyInstaller-safe)
    sys.exit(main())
