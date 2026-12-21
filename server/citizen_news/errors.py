from rest_framework.response import Response

def structured_error(error: str, code: str, *, details=None, status: int = 400) -> Response:
    return Response(
        {'error': error, 'code': code, 'details': details if details is not None else {}},
        status=status,
    )
