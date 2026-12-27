"""Prova o servidor MCP com o cliente oficial do protocolo (pip install mcp).

    python tests/test_aimcp_stdio.py <caminho do test_aimcp_stdio compilado>
"""
import asyncio
import sys

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


def field(obj, *names):
    """O cliente mudou os nomes de camelCase para snake_case entre as versoes."""
    for name in names:
        if hasattr(obj, name):
            return getattr(obj, name)
    raise AttributeError(names)


async def main(binary):
    params = StdioServerParameters(command=binary, args=["--serve"])
    async with stdio_client(params) as (reader, writer):
        async with ClientSession(reader, writer) as session:
            hello = await session.initialize()
            assert field(hello, "serverInfo", "server_info").name == "teste-lazarus"
            tools = {t.name: t for t in (await session.list_tools()).tools}
            assert set(tools) == {"sum", "echo", "list", "erase"}, tools
            answer = await session.call_tool("sum", {"a": 20, "b": 22})
            assert answer.content[0].text == "42"
            text = "Açúcar, 漢字 e\nduas linhas"
            answer = await session.call_tool("echo", {"text": text})
            assert answer.content[0].text == text, answer.content[0].text
            answer = await session.call_tool("list", {})
            assert field(answer, "structuredContent", "structured_content") == {"data": ["um", "dois"]}
            answer = await session.call_tool("erase", {})
            assert field(answer, "isError", "is_error"), "apagar sem confirmar"
            guide = await session.read_resource("memory://guia")
            assert guide.contents[0].text == "Texto do guia."
            await session.send_ping()
            print("PASS cliente oficial, protocolo", field(hello, "protocolVersion", "protocol_version"))


asyncio.run(asyncio.wait_for(main(sys.argv[1]), 30))
