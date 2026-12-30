# Contributing

Contributions, bug reports, and ideas are welcome!

## Reporting Issues
When opening an issue, please include:
- Your Mac model (e.g., MacBook Air M2, MacBook Pro M4)
- Your macOS version
- Output from the sensor check (plays no audio):
  ```bash
  /Applications/TouchGuard.app/Contents/MacOS/TouchGuard --check-sensor
  ```

## Pull Requests
1. Fork the repository and create a branch for your change.
2. Make your edits in `Sources/`, `scripts/`, or `TouchGuard.icon/`.
3. Verify the app builds cleanly with:
   ```bash
   zsh scripts/build.sh
   ```
4. Open a pull request describing what you changed and how you tested it.
