from google.protobuf.internal import containers as _containers
from google.protobuf.internal import enum_type_wrapper as _enum_type_wrapper
from google.protobuf import descriptor as _descriptor
from google.protobuf import message as _message
from collections.abc import Iterable as _Iterable, Mapping as _Mapping
from typing import ClassVar as _ClassVar, Optional as _Optional, Union as _Union

DESCRIPTOR: _descriptor.FileDescriptor

class Kind(int, metaclass=_enum_type_wrapper.EnumTypeWrapper):
    __slots__ = ()
    KIND_UNKNOWN: _ClassVar[Kind]
    KIND_PART: _ClassVar[Kind]
    KIND_TOOL: _ClassVar[Kind]
    KIND_BOOK: _ClassVar[Kind]
KIND_UNKNOWN: Kind
KIND_PART: Kind
KIND_TOOL: Kind
KIND_BOOK: Kind

class GetItemRequest(_message.Message):
    __slots__ = ("id",)
    ID_FIELD_NUMBER: _ClassVar[int]
    id: int
    def __init__(self, id: _Optional[int] = ...) -> None: ...

class Item(_message.Message):
    __slots__ = ("id", "name", "price_cents", "stock", "kind", "tags", "weight_kg", "active", "related")
    ID_FIELD_NUMBER: _ClassVar[int]
    NAME_FIELD_NUMBER: _ClassVar[int]
    PRICE_CENTS_FIELD_NUMBER: _ClassVar[int]
    STOCK_FIELD_NUMBER: _ClassVar[int]
    KIND_FIELD_NUMBER: _ClassVar[int]
    TAGS_FIELD_NUMBER: _ClassVar[int]
    WEIGHT_KG_FIELD_NUMBER: _ClassVar[int]
    ACTIVE_FIELD_NUMBER: _ClassVar[int]
    RELATED_FIELD_NUMBER: _ClassVar[int]
    id: int
    name: str
    price_cents: int
    stock: int
    kind: Kind
    tags: _containers.RepeatedScalarFieldContainer[str]
    weight_kg: float
    active: bool
    related: _containers.RepeatedScalarFieldContainer[int]
    def __init__(self, id: _Optional[int] = ..., name: _Optional[str] = ..., price_cents: _Optional[int] = ..., stock: _Optional[int] = ..., kind: _Optional[_Union[Kind, str]] = ..., tags: _Optional[_Iterable[str]] = ..., weight_kg: _Optional[float] = ..., active: _Optional[bool] = ..., related: _Optional[_Iterable[int]] = ...) -> None: ...

class Line(_message.Message):
    __slots__ = ("item_id", "quantity")
    ITEM_ID_FIELD_NUMBER: _ClassVar[int]
    QUANTITY_FIELD_NUMBER: _ClassVar[int]
    item_id: int
    quantity: int
    def __init__(self, item_id: _Optional[int] = ..., quantity: _Optional[int] = ...) -> None: ...

class QuoteRequest(_message.Message):
    __slots__ = ("customer", "lines", "token")
    CUSTOMER_FIELD_NUMBER: _ClassVar[int]
    LINES_FIELD_NUMBER: _ClassVar[int]
    TOKEN_FIELD_NUMBER: _ClassVar[int]
    customer: str
    lines: _containers.RepeatedCompositeFieldContainer[Line]
    token: bytes
    def __init__(self, customer: _Optional[str] = ..., lines: _Optional[_Iterable[_Union[Line, _Mapping]]] = ..., token: _Optional[bytes] = ...) -> None: ...

class QuotedLine(_message.Message):
    __slots__ = ("line", "cents")
    LINE_FIELD_NUMBER: _ClassVar[int]
    CENTS_FIELD_NUMBER: _ClassVar[int]
    line: Line
    cents: int
    def __init__(self, line: _Optional[_Union[Line, _Mapping]] = ..., cents: _Optional[int] = ...) -> None: ...

class QuoteReply(_message.Message):
    __slots__ = ("customer", "lines", "total_cents", "token_sum")
    CUSTOMER_FIELD_NUMBER: _ClassVar[int]
    LINES_FIELD_NUMBER: _ClassVar[int]
    TOTAL_CENTS_FIELD_NUMBER: _ClassVar[int]
    TOKEN_SUM_FIELD_NUMBER: _ClassVar[int]
    customer: str
    lines: _containers.RepeatedCompositeFieldContainer[QuotedLine]
    total_cents: int
    token_sum: int
    def __init__(self, customer: _Optional[str] = ..., lines: _Optional[_Iterable[_Union[QuotedLine, _Mapping]]] = ..., total_cents: _Optional[int] = ..., token_sum: _Optional[int] = ...) -> None: ...

class ListItemsRequest(_message.Message):
    __slots__ = ("first", "count")
    FIRST_FIELD_NUMBER: _ClassVar[int]
    COUNT_FIELD_NUMBER: _ClassVar[int]
    first: int
    count: int
    def __init__(self, first: _Optional[int] = ..., count: _Optional[int] = ...) -> None: ...

class Summary(_message.Message):
    __slots__ = ("lines", "units", "total_cents")
    LINES_FIELD_NUMBER: _ClassVar[int]
    UNITS_FIELD_NUMBER: _ClassVar[int]
    TOTAL_CENTS_FIELD_NUMBER: _ClassVar[int]
    lines: int
    units: int
    total_cents: int
    def __init__(self, lines: _Optional[int] = ..., units: _Optional[int] = ..., total_cents: _Optional[int] = ...) -> None: ...
