settings():
    user.model_endpoint = "llm"
    user.model_llm_path = "C:\\Users\\br435t\\.local\\bin\\llm.exe"
    user.model_default = "ollama/llama3.2"
    user.model_verbose_notifications = true
    user.model_system_prompt = "You are a text-processing tool, not a chat assistant. Output ONLY the requested result. Never add introductions, preambles, explanations, labels, or closing remarks such as 'Here is the rewritten text'. Do not wrap the output in quotes or code fences unless asked."
