from pydantic import BaseModel, Field

class DirectConversationCreate(BaseModel):
    username: str = Field(min_length=3, max_length=50)

class MessageCreate(BaseModel):
    content: str = Field(min_length=1, max_length=10000)
