"""Feed v1 records. Field names follow the JSON contract (camelCase) via aliases."""

from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field
from pydantic.alias_generators import to_camel

State = Literal["open", "closed", "good", "fair", "poor", "unknown"]
FacilityKind = Literal["arena", "covered", "outdoor"]
SourceKind = Literal["html-status", "html-schedule", "pdf-schedule", "rule"]


class Model(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True, extra="forbid")

    def dump(self) -> dict:
        return self.model_dump(by_alias=True, mode="json", exclude_none=False)


class Links(Model):
    city_page: str | None = None
    rules: list[str] = Field(default_factory=list)


class Facility(Model):
    id: str
    name: str
    city: str
    kind: FacilityKind
    lat: float | None
    lng: float | None
    address: str | None
    links: Links


class Status(Model):
    facility_id: str
    state: State
    raw_label: str | None
    city_updated_at: str | None
    observed_at: str
    source_id: str
    stale: bool = False


class SourceEntry(Model):
    id: str
    url: str
    kind: SourceKind
    ok: bool
    fetched_at: str | None
    last_success_at: str | None
    error: str | None


class SourceResult(Model):
    """What a parser returns for one logical source."""

    status: list[Status] = Field(default_factory=list)
    warnings: list[str] = Field(default_factory=list)


Activity = Literal["public_skate", "family_hockey", "shinny", "stick_puck", "ringette", "other"]
Method = Literal["html", "pdf", "llm", "rule", "manual"]


class Session(Model):
    id: str
    facility_id: str
    activity: Activity
    title: str
    raw_label: str
    age_min: int | None
    age_max: int | None
    start: str
    end: str
    source_id: str
    method: Method
    stale: bool = False
    registration: bool = False
    # Where to sign up, when the city links its sign-up form for this session.
    registration_url: str | None = None
    # Other activities the session also counts as (a mixed "mini shinny / ringette").
    also_activities: list[Activity] = Field(default_factory=list)

    def dump(self) -> dict:
        """Leaves `alsoActivities` and `registrationUrl` out when there are none, as most
        sessions have."""
        data = super().dump()
        if not data["alsoActivities"]:
            del data["alsoActivities"]
        if data["registrationUrl"] is None:
            del data["registrationUrl"]
        return data


class Notice(Model):
    facility_id: str
    text: str
    from_: str | None = Field(default=None, alias="from")
    to: str | None = None
    url: str | None = None


class ScheduleResult(Model):
    """What a schedule parser returns: sessions plus the document's own date range."""

    sessions: list[Session] = Field(default_factory=list)
    notices: list[Notice] = Field(default_factory=list)
    valid_from: str | None = None
    valid_to: str | None = None
    warnings: list[str] = Field(default_factory=list)
    unmatched_labels: list[str] = Field(default_factory=list)
