from pydantic import BaseModel


class ValidationIssue(BaseModel):
    location: list[str | int]
    message: str
    type: str


class ErrorData(BaseModel):
    code: str
    message: str


class ValidationErrorData(ErrorData):
    details: list[ValidationIssue]


class ApiErrorResponse(BaseModel):
    error: ErrorData


class ApiValidationErrorResponse(BaseModel):
    error: ValidationErrorData
