from pydantic import BaseModel, Field

class WorkspaceCreate(BaseModel):
    name: str = Field(min_length=2, max_length=100)
    description: str | None = Field(default=None, max_length=1000)

class MemberAdd(BaseModel):
    email: str = Field(min_length=5, max_length=254)

class ChannelCreate(BaseModel):
    name: str = Field(min_length=2, max_length=80, pattern=r"^[a-zA-Z0-9_-]+$")
    description: str | None = Field(default=None, max_length=1000)
