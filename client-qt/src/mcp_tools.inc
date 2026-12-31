R"schema([
  {
    "name": "sidera_save_replay",
    "description": "Save the active practice before stopping it. Wait for canSaveReplay. Optional name must be a filename without a directory. Returns path, name and size.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "sessionId": {"type":"string"},
        "expectedSeq": {"type":"integer"},
        "commandId": {"type":"string"},
        "name": {"type":"string"}
      },
      "required": ["sessionId","expectedSeq","commandId"],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_status",
    "description": "Check practice or custom network room. Use sessionId and seq. Network needs separate permission on an attached window. No arena or spectator control.",
    "inputSchema": {
      "properties": {},
      "title": "sidera_statusArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_decks",
    "description": "List local YDK decks. Use returned deckId to start practice.",
    "inputSchema": {
      "properties": {
        "category": {
          "default": "",
          "title": "Category",
          "type": "string"
        }
      },
      "title": "sidera_decksArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_deck",
    "description": "Read card codes in main, extra and side, including duplicates.",
    "inputSchema": {
      "properties": {
        "deckId": {
          "title": "Deckid",
          "type": "string"
        }
      },
      "required": [
        "deckId"
      ],
      "title": "sidera_deckArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_cards",
    "description": "Read local card details for 1 to 32 codes.",
    "inputSchema": {
      "properties": {
        "codes": {
          "items": {
            "exclusiveMinimum": 0,
            "maximum": 4294967295,
            "type": "integer"
          },
          "title": "Codes",
          "type": "array"
        }
      },
      "required": [
        "codes"
      ],
      "title": "sidera_cardsArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_start",
    "description": "Start an isolated duel. Optional 1-20 main deck cards as fixed opening. Use a unique commandId.",
    "inputSchema": {
      "properties": {
        "deckId": {
          "title": "Deckid",
          "type": "string"
        },
        "commandId": {
          "title": "Commandid",
          "type": "string"
        },
        "opening": {
          "anyOf": [
            {
              "items": {
                "exclusiveMinimum": 0,
                "maximum": 4294967295,
                "type": "integer"
              },
              "type": "array"
            },
            {
              "type": "null"
            }
          ],
          "default": null,
          "title": "Opening"
        }
      },
      "required": [
        "deckId",
        "commandId"
      ],
      "title": "sidera_startArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_state",
    "description": "Read current practice or network state, room and legal choices. Use only this question\u2019s IDs.",
    "inputSchema": {
      "properties": {
        "sessionId": {
          "title": "Sessionid",
          "type": "string"
        }
      },
      "required": [
        "sessionId"
      ],
      "title": "sidera_stateArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_wait",
    "description": "Wait for a newer snapshot. Call again if still resolving. Timeout never plays a move.",
    "inputSchema": {
      "properties": {
        "sessionId": {
          "title": "Sessionid",
          "type": "string"
        },
        "afterSeq": {
          "title": "Afterseq",
          "type": "integer"
        },
        "timeoutMs": {
          "default": 15000,
          "title": "Timeoutms",
          "type": "integer"
        }
      },
      "required": [
        "sessionId",
        "afterSeq"
      ],
      "title": "sidera_waitArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_act",
    "description": "Answer one pending question. Use pick with string ids, allocate, declare, finish or cancel. Reread state afterwards.",
    "inputSchema": {
      "$defs": {
        "Allocate": {
          "additionalProperties": false,
          "properties": {
            "type": {
              "const": "allocate",
              "title": "Type",
              "type": "string"
            },
            "amounts": {
              "items": {
                "$ref": "#/$defs/Amount"
              },
              "maxItems": 255,
              "minItems": 1,
              "title": "Amounts",
              "type": "array"
            }
          },
          "required": [
            "type",
            "amounts"
          ],
          "title": "Allocate",
          "type": "object"
        },
        "Amount": {
          "additionalProperties": false,
          "properties": {
            "id": {
              "title": "Id",
              "type": "string"
            },
            "count": {
              "maximum": 65535,
              "minimum": 0,
              "title": "Count",
              "type": "integer"
            }
          },
          "required": [
            "id",
            "count"
          ],
          "title": "Amount",
          "type": "object"
        },
        "Declare": {
          "additionalProperties": false,
          "properties": {
            "type": {
              "const": "declare",
              "title": "Type",
              "type": "string"
            },
            "code": {
              "exclusiveMinimum": 0,
              "maximum": 4294967295,
              "title": "Code",
              "type": "integer"
            }
          },
          "required": [
            "type",
            "code"
          ],
          "title": "Declare",
          "type": "object"
        },
        "End": {
          "additionalProperties": false,
          "properties": {
            "type": {
              "enum": [
                "finish",
                "cancel"
              ],
              "title": "Type",
              "type": "string"
            }
          },
          "required": [
            "type"
          ],
          "title": "End",
          "type": "object"
        },
        "Pick": {
          "additionalProperties": false,
          "properties": {
            "type": {
              "const": "pick",
              "title": "Type",
              "type": "string"
            },
            "ids": {
              "items": {
                "type": "string"
              },
              "maxItems": 255,
              "minItems": 1,
              "title": "Ids",
              "type": "array"
            }
          },
          "required": [
            "type",
            "ids"
          ],
          "title": "Pick",
          "type": "object"
        }
      },
      "properties": {
        "sessionId": {
          "title": "Sessionid",
          "type": "string"
        },
        "expectedSeq": {
          "title": "Expectedseq",
          "type": "integer"
        },
        "questionId": {
          "title": "Questionid",
          "type": "string"
        },
        "commandId": {
          "title": "Commandid",
          "type": "string"
        },
        "answer": {
          "anyOf": [
            {
              "$ref": "#/$defs/Pick"
            },
            {
              "$ref": "#/$defs/Allocate"
            },
            {
              "$ref": "#/$defs/Declare"
            },
            {
              "$ref": "#/$defs/End"
            }
          ],
          "title": "Answer"
        }
      },
      "required": [
        "sessionId",
        "expectedSeq",
        "questionId",
        "commandId",
        "answer"
      ],
      "title": "sidera_actArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_practice",
    "description": "Practice only. Undo, retry, stop, release or resume. Use current sessionId and seq.",
    "inputSchema": {
      "properties": {
        "sessionId": {
          "title": "Sessionid",
          "type": "string"
        },
        "expectedSeq": {
          "title": "Expectedseq",
          "type": "integer"
        },
        "commandId": {
          "title": "Commandid",
          "type": "string"
        },
        "op": {
          "enum": [
            "undo",
            "retry_same_deal",
            "stop",
            "release",
            "resume"
          ],
          "title": "Op",
          "type": "string"
        }
      },
      "required": [
        "sessionId",
        "expectedSeq",
        "commandId",
        "op"
      ],
      "title": "sidera_practiceArguments",
      "type": "object"
    }
  },
  {
    "name": "sidera_join",
    "description": "Join a custom YGOPro server as player. Poll state for lobby before ready. Protocol defaults to 0x1362.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "commandId": {
          "type": "string"
        },
        "address": {
          "type": "string"
        },
        "port": {
          "type": "integer",
          "minimum": 1,
          "maximum": 65535
        },
        "nickname": {
          "type": "string"
        },
        "password": {
          "type": "string"
        },
        "version": {
          "type": "integer"
        }
      },
      "required": [
        "commandId",
        "address",
        "port",
        "nickname"
      ],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_create",
    "description": "Create a custom room on an existing YGOPro server. No server is started. Default single duel.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "commandId": {
          "type": "string"
        },
        "address": {
          "type": "string"
        },
        "port": {
          "type": "integer",
          "minimum": 1,
          "maximum": 65535
        },
        "nickname": {
          "type": "string"
        },
        "password": {
          "type": "string"
        },
        "roomName": {
          "type": "string"
        },
        "startLP": {"type":"integer","minimum":1,"maximum":999999},
        "timeLimit": {"type":"integer","minimum":0,"maximum":65535},
        "match": {
          "type": "boolean"
        }
      },
      "required": [
        "commandId",
        "address",
        "port",
        "nickname",
        "roomName"
      ],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_room",
    "description": "Read players, readiness, score, timers and the current network session. No chat or credentials.",
    "inputSchema": {
      "type": "object",
      "properties": {},
      "required": [],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_ready",
    "description": "Submit deckId and ready up in the lobby. For unready pass ready=false without deckId. Wait for server confirmation.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "commandId": {
          "type": "string"
        },
        "sessionId": {
          "type": "string"
        },
        "expectedSeq": {
          "type": "integer"
        },
        "deckId": {
          "type": "string"
        },
        "ready": {
          "type": "boolean"
        }
      },
      "required": [
        "commandId",
        "sessionId",
        "expectedSeq"
      ],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_start_duel",
    "description": "Request start as host after all players are ready.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "commandId": {
          "type": "string"
        },
        "sessionId": {
          "type": "string"
        },
        "expectedSeq": {
          "type": "integer"
        }
      },
      "required": [
        "commandId",
        "sessionId",
        "expectedSeq"
      ],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_leave",
    "description": "Leave lobby or completed room. Cannot forfeit an active duel.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "commandId": {
          "type": "string"
        },
        "sessionId": {
          "type": "string"
        },
        "expectedSeq": {
          "type": "integer"
        }
      },
      "required": [
        "commandId",
        "sessionId",
        "expectedSeq"
      ],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_control",
    "description": "Network only. Release to player or resume an existing custom game on user request.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "commandId": {
          "type": "string"
        },
        "sessionId": {
          "type": "string"
        },
        "expectedSeq": {
          "type": "integer"
        },
        "op": {
          "type": "string",
          "enum": [
            "resume",
            "release"
          ]
        }
      },
      "required": [
        "commandId",
        "sessionId",
        "expectedSeq",
        "op"
      ],
      "additionalProperties": false
    }
  },
  {
    "name": "sidera_side_submit",
    "description": "Submit an existing deckId during siding. Client validates the same card pool.",
    "inputSchema": {
      "type": "object",
      "properties": {
        "commandId": {
          "type": "string"
        },
        "sessionId": {
          "type": "string"
        },
        "expectedSeq": {
          "type": "integer"
        },
        "deckId": {
          "type": "string"
        }
      },
      "required": [
        "commandId",
        "sessionId",
        "expectedSeq",
        "deckId"
      ],
      "additionalProperties": false
    }
  }
])schema"
