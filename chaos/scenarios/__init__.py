from scenarios.kill_pod import KillPod
from scenarios.bad_image import BadImage
from scenarios.readiness_broken import ReadinessBroken
from scenarios.wrong_db_password import WrongDbPassword
from scenarios.network_deny import NetworkDeny
from scenarios.security_context import SecurityContext
from scenarios.pvc_wrong_claim import PvcWrongClaim

ALL_SCENARIOS = [
    KillPod(),
    BadImage(),
    ReadinessBroken(),
    WrongDbPassword(),
    NetworkDeny(),
    SecurityContext(),
    PvcWrongClaim(),
]
