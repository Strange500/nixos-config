"""Called in the WebUI lifespan after migrations, before plugin discovery."""

import os
from pathlib import Path


async def register():
    from open_webui.models.functions import FunctionForm, Functions
    from open_webui.models.users import Users

    fid = "personnel"
    marker = "Managed by QGroget NixOS"
    current = await Functions.get_function_by_id(fid)
    if current and (current.type != "pipe" or current.meta.description != marker):
        raise RuntimeError("Reserved WebUI function id already in use")
    if os.environ.get("PERSONNEL_NATIVE") != "1":
        if current and current.is_active:
            await Functions.update_function_by_id(fid, {"is_active": False})
        return
    admin = await Users.get_super_admin_user()
    if not admin:
        return  # First installation: register on restart after SSO bootstrap.
    code = Path(os.environ["PERSONNEL_PIPE"]).read_text()
    compile(code, "<personnel>", "exec")
    if not current:
        form = FunctionForm(id=fid, name="Personnel", content=code, meta={"description": marker})
        current = await Functions.insert_new_function(admin.id, "pipe", form)
    if current.content != code or not current.is_active:
        await Functions.update_function_by_id(
            fid, {"content": code, "is_active": True}, user_id=admin.id
        )
