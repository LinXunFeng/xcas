# Use one passthrough target for CLI and IDE launches

An IDE may only allow replacing the executable while retaining all arguments. Use an environment variable to select the executable in that case and an explicit command boundary in the CLI, so target arguments never collide with xcas commands. Both routes share cache handling and can forward new tools without a registry or companion scripts.
