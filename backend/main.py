
import os
import time
from contextlib import asynccontextmanager

import httpx
from dotenv import load_dotenv
from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware


# =====================================================
# 1. ENVIRONMENT CONFIGURATION
# =====================================================

BASE_DIR = os.path.dirname(os.path.abspath(__file__))

load_dotenv(os.path.join(BASE_DIR, ".env"))

GEOAPIFY_API_KEY = os.getenv("GEOAPIFY_API_KEY", "").strip()

GEOAPIFY_URL = "https://api.geoapify.com/v1/geocode/search"

CACHE_DURATION = 3600
search_cache = {}


# =====================================================
# 2. APPLICATION STARTUP
# =====================================================

@asynccontextmanager
async def lifespan(app: FastAPI):
    print("====================================")
    print("GEOPOST AI BACKEND STARTING")
    print("====================================")

    if GEOAPIFY_API_KEY:
        print("Geoapify API key: CONFIGURED")
    else:
        print("WARNING: Geoapify API key is missing.")

    yield

    print("GEOPOST AI backend stopped.")


# =====================================================
# 3. FASTAPI APPLICATION
# =====================================================

app = FastAPI(
    title="GEOPOST AI API",
    description="Digital Address Intelligence System",
    version="1.0.0",
    lifespan=lifespan,
)


# =====================================================
# 4. CORS CONFIGURATION
# =====================================================

app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "http://localhost:3000",
        "http://127.0.0.1:3000",
    ],
    allow_credentials=False,
    allow_methods=["GET", "POST"],
    allow_headers=["*"],
)


# =====================================================
# 5. ROOT ENDPOINT
# =====================================================

@app.get("/")
async def root():
    return {
        "application": "GEOPOST AI",
        "message": "Backend is running",
        "status": "success",
    }


# =====================================================
# 6. HEALTH CHECK
# =====================================================

@app.get("/health")
async def health():
    return {
        "status": "healthy",
        "service": "geopost-ai-backend",
        "geocoding_configured": bool(GEOAPIFY_API_KEY),
    }


# =====================================================
# 7. ADDRESS SEARCH
# =====================================================

@app.get("/api/v1/geocoding/search")
async def search_addresses(
    q: str = Query(
        ...,
        min_length=3,
        max_length=200,
        description="Search address, landmark or place",
    ),
    limit: int = Query(
        default=5,
        ge=1,
        le=10,
    ),
):

    # Check API key

    if not GEOAPIFY_API_KEY:
        raise HTTPException(
            status_code=503,
            detail="Geoapify API key is not configured.",
        )

    query = q.strip()

    if len(query) < 3:
        raise HTTPException(
            status_code=422,
            detail="Please enter at least 3 characters.",
        )

    # =================================================
    # 8. SEARCH CACHE
    # =================================================

    cache_key = (query.lower(), limit)

    cached = search_cache.get(cache_key)

    if cached:
        age = time.time() - cached["time"]

        if age < CACHE_DURATION:
            return {
                "query": query,
                "cached": True,
                "results": cached["results"],
            }

    # =================================================
    # 9. GEOAPIFY REQUEST
    # =================================================

    params = {
        "text": query,
        "format": "json",
        "limit": limit,
        "filter": "countrycode:in",
        "apiKey": GEOAPIFY_API_KEY,
    }

    try:

        async with httpx.AsyncClient(
            timeout=20.0
        ) as client:

            response = await client.get(
                GEOAPIFY_URL,
                params=params,
            )

        response.raise_for_status()

        data = response.json()

    # =================================================
    # 10. TIMEOUT ERROR
    # =================================================

    except httpx.TimeoutException:

        print("GEOAPIFY ERROR: REQUEST TIMEOUT")

        raise HTTPException(
            status_code=504,
            detail="Address search timed out. Please try again.",
        )

    # =================================================
    # 11. PROVIDER HTTP ERROR
    # =================================================

    except httpx.HTTPStatusError as e:

        provider_status = e.response.status_code
        provider_body = e.response.text[:1000]

        # Never print the complete request URL.
        # It contains the private API key.

        print("====================================")
        print("GEOAPIFY ERROR STATUS:", provider_status)
        print("GEOAPIFY ERROR BODY:", provider_body)
        print("====================================")

        raise HTTPException(
            status_code=502,
            detail={
                "message": "Geocoding provider returned an error.",
                "provider_status": provider_status,
                "provider_error": provider_body,
            },
        )

    # =================================================
    # 12. NETWORK ERROR
    # =================================================

    except httpx.RequestError as e:

        print(
            "GEOAPIFY NETWORK ERROR:",
            type(e).__name__,
        )

        raise HTTPException(
            status_code=502,
            detail="Unable to connect to Geoapify.",
        )

    # =================================================
    # 13. INVALID RESPONSE
    # =================================================

    except ValueError:

        print("GEOAPIFY ERROR: INVALID JSON RESPONSE")

        raise HTTPException(
            status_code=502,
            detail="Invalid response from Geoapify.",
        )

    # =================================================
    # 14. PROCESS RESULTS
    # =================================================

    results = []

    for item in data.get("results", []):

        latitude = item.get("lat")
        longitude = item.get("lon")

        if latitude is None or longitude is None:
            continue

        results.append({
            "formatted": item.get(
                "formatted",
                "Unknown location",
            ),
            "lat": latitude,
            "lon": longitude,
            "result_type": item.get(
                "result_type",
                "unknown",
            ),
            "country": item.get("country"),
            "state": item.get("state"),
            "city": item.get("city"),
            "postcode": item.get("postcode"),
        })

    # =================================================
    # 15. SAVE CACHE
    # =================================================

    search_cache[cache_key] = {
        "time": time.time(),
        "results": results,
    }

    # =================================================
    # 16. API RESPONSE
    # =================================================

    return {
        "query": query,
        "cached": False,
        "total_results": len(results),
        "results": results,
    }


# =====================================================
# 17. RUN SERVER
# =====================================================

if __name__ == "__main__":

    import uvicorn

    uvicorn.run(
        "main:app",
        host="0.0.0.0",
        port=8000,
        reload=True,
    )
