import json
import plistlib
import re
import subprocess

CONFIG_PATH = "app/tool/webcross/config/ios_signing.local.json"
EXAMPLE_PATH = "app/tool/webcross/config/ios_signing.example.json"
PROJECT_PATH = "app/ios/Runner.xcodeproj/project.pbxproj"
SIGNING_TARGETS = ("Runner", "ShareExtension", "CompanionWidget")


def load_team_id(root):
    try:
        config = json.loads((root / CONFIG_PATH).read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise ValueError(f"请将 {EXAMPLE_PATH} 复制为 {CONFIG_PATH} 并填写 Apple Team ID。") from None
    except ValueError:
        raise ValueError(f"{CONFIG_PATH} 不是有效的 JSON。") from None
    team_id = config.get("teamId") if isinstance(config, dict) else None
    if not isinstance(team_id, str) or not re.fullmatch(r"[A-Z0-9]{10}", team_id) or team_id == "YOURTEAMID":
        raise ValueError(f"{CONFIG_PATH} 的 teamId 必须是实际的 10 位 Apple Team ID。")
    return team_id


def apply_ios_signing(stage, team_id, build_configuration):
    project_path = stage / PROJECT_PATH
    data = subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", "--", project_path])
    project = plistlib.loads(data)
    objects = project["objects"]
    targets = (objects[object_id] for object_id in objects[project["rootObject"]]["targets"])
    settings_by_target = {}
    for target in targets:
        if target["isa"] != "PBXNativeTarget" or target["name"] not in SIGNING_TARGETS:
            continue
        configuration = objects[target["buildConfigurationList"]]
        matches = [
            objects[object_id]["buildSettings"]
            for object_id in configuration["buildConfigurations"]
            if objects[object_id]["name"] == build_configuration
        ]
        if len(matches) != 1 or target["name"] in settings_by_target:
            raise ValueError(f"iOS 目标 {target['name']} 必须有且只有一个 {build_configuration} 配置。")
        settings_by_target[target["name"]] = matches[0]

    missing = [target for target in SIGNING_TARGETS if target not in settings_by_target]
    if missing:
        raise ValueError(f"iOS 工程缺少 {build_configuration} 签名目标：{'、'.join(missing)}。")

    for settings in settings_by_target.values():
        settings["DEVELOPMENT_TEAM"] = team_id
        settings["CODE_SIGN_STYLE"] = "Automatic"
        settings.pop("PROVISIONING_PROFILE", None)
        settings.pop("PROVISIONING_PROFILE_SPECIFIER", None)
    project_path.write_bytes(plistlib.dumps(project, sort_keys=False))
    subprocess.run(["plutil", "-lint", "--", project_path], check=True, stdout=subprocess.DEVNULL)
