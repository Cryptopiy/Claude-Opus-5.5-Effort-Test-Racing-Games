"""Save the project's master .blend from inside Blender (via mcp_call.py --code-file): restores the collection
visibility the traffic / city scripts toggled and refuses to save any other open file."""
import os

__p = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'traffic', 'traffic_common.py')
exec(compile(open(__p, encoding='utf-8').read(), __p, 'exec'), {'__name__': '__main__', '__file__': __p, 'STEP': 'save'})
